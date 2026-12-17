import Foundation
import os

public final class RealtimeTranscriptService: TranscriptService, @unchecked Sendable {
    public typealias TelemetryHook = @Sendable (_ source: String, _ event: RealtimeTranscriptEvent) -> Void
    typealias Client = OpenAIRealtimeTranscriptionClient

    public let finishesStreamOnStop = true
    private let credentials: OpenAICredentials
    private let audioService: any AudioCaptureService
    private let sessionConfig: RealtimeSessionConfig
    private let telemetryHook: TelemetryHook?
    private let makeClient: @Sendable (Client.ClientConfig) -> Client

    private let lock = OSAllocatedUnfairLock()
    private var clients: [Client] = []
    private var feederTasks: [Task<Void, Never>] = []
    private var receiverTasks: [Task<Void, Never>] = []
    private var disconnectTask: Task<Void, Never>?
    private var segmentsBroadcast = Broadcast<TranscriptSegment>()
    private var historyByItem: [String: (id: UUID, timestamp: Date)] = [:]
    private var history: [UUID: TranscriptSegment] = [:]
    private var currentMeetingID: Meeting.ID?

    public convenience init(
        credentials: OpenAICredentials,
        audioService: any AudioCaptureService,
        sessionConfig: RealtimeSessionConfig = .init(),
        telemetryHook: TelemetryHook? = nil
    ) {
        self.init(
            credentials: credentials,
            audioService: audioService,
            sessionConfig: sessionConfig,
            telemetryHook: telemetryHook,
            makeClient: { Client(config: $0) }
        )
    }

    init(
        credentials: OpenAICredentials,
        audioService: any AudioCaptureService,
        sessionConfig: RealtimeSessionConfig = .init(),
        telemetryHook: TelemetryHook? = nil,
        makeClient: @escaping @Sendable (Client.ClientConfig) -> Client
    ) {
        self.credentials = credentials
        self.audioService = audioService
        self.sessionConfig = sessionConfig
        self.telemetryHook = telemetryHook
        self.makeClient = makeClient
    }

    public var backlog: [TranscriptSegment] {
        get async {
            let snapshot = lock.withLock { history }
            return snapshot.values.sorted { $0.timestamp < $1.timestamp }
        }
    }

    public func stream() -> AsyncStream<TranscriptSegment> {
        lock.withLock { segmentsBroadcast.subscribe() }
    }

    public func start(meetingID: Meeting.ID? = nil, language: String? = nil) {
        let apiKey = credentials.currentKey()
        let missingKey = lock.withLock {
            guard clients.isEmpty, disconnectTask == nil else { return false }
            if meetingID == nil || currentMeetingID != meetingID {
                history = [:]
            }
            historyByItem = [:]
            currentMeetingID = meetingID
            guard let apiKey, !apiKey.isEmpty else { return true }
            var config = sessionConfig
            if let language { config.language = Self.normalizeSTTLanguage(language) }

            let mic = makeClient(.init(apiKey: apiKey, session: config, label: "mic"))
            let system = makeClient(.init(apiKey: apiKey, session: config, label: "system"))
            clients = [mic, system]
            receiverTasks = [
                receive(from: mic, speaker: .me, label: "mic"),
                receive(from: system, speaker: .participant(name: "Others"), label: "system"),
            ]
            clients.forEach { $0.start() }
            startFeeders()
            return false
        }
        if missingKey { telemetryHook?("stt", .error(message: "openai_key_missing")) }
    }

    public func suspend() async {
        let (feeders, barriers) = lock.withLock {
            let barriers = clients.compactMap { $0.beginSuspension() }
            let snapshot = feederTasks
            feederTasks = []
            return (snapshot, barriers)
        }
        feeders.forEach { $0.cancel() }
        for task in feeders + barriers { await task.value }
    }

    public func resume() async {
        lock.withLock {
            guard !clients.isEmpty, feederTasks.isEmpty, disconnectTask == nil else { return }
            clients.forEach { $0.resume() }
            startFeeders()
        }
    }

    private func startFeeders() {
        feederTasks = zip(clients, [audioService.microphoneFrames(), audioService.systemAudioFrames()]).map { client, frames in
            Task.detached(priority: .userInitiated) {
                for await frame in frames {
                    if Task.isCancelled { return }
                    client.send(frame)
                }
            }
        }
    }

    public func disconnect() async {
        let task = lock.withLock {
            if let disconnectTask { return disconnectTask }
            let task = Task { [clients, feederTasks, receiverTasks] in
                feederTasks.forEach { $0.cancel() }
                for feeder in feederTasks { await feeder.value }
                await withTaskGroup(of: Void.self) { group in
                    for client in clients {
                        group.addTask {
                            await client.stop()
                            client.events.finish()
                        }
                    }
                }
                for receiver in receiverTasks { await receiver.value }
                lock.withLock {
                    self.clients = []
                    self.feederTasks = []
                    self.receiverTasks = []
                    self.disconnectTask = nil
                }
            }
            disconnectTask = task
            return task
        }
        await task.value
    }

    public func stop() async {
        await disconnect()
        let previous = lock.withLock {
            currentMeetingID = nil
            let previous = segmentsBroadcast
            segmentsBroadcast = Broadcast()
            return previous
        }
        previous.finish()
    }

    private func receive(from client: Client, speaker: Speaker, label: String) -> Task<Void, Never> {
        let events = client.events.subscribe()
        return Task { [weak self] in
            for await event in events {
                guard let self else { return }
                telemetryHook?(label, event)
                switch event {
                case .audioCommitted(let itemID, let timestamp):
                    // Finals can arrive in a different order from their committed turns.
                    lock.withLock { _ = identity(for: "\(label)#\(itemID)", timestamp: timestamp) }
                case .partial(let itemID, let text, let timestamp):
                    emit(key: "\(label)#\(itemID)", speaker: speaker, text: text, isFinal: false, timestamp: timestamp)
                case .finalized(let itemID, let text, let timestamp):
                    emit(key: "\(label)#\(itemID)", speaker: speaker, text: text, isFinal: true, timestamp: timestamp)
                case .error, .connected, .ready, .disconnected:
                    continue
                }
            }
        }
    }

    private func identity(for key: String, timestamp: Date) -> (id: UUID, timestamp: Date) {
        if let item = historyByItem[key] { return item }
        let item = (id: UUID(), timestamp: timestamp)
        historyByItem[key] = item
        return item
    }

    private func emit(key: String, speaker: Speaker, text: String, isFinal: Bool, timestamp: Date) {
        guard !text.isEmpty else { return }
        let (segment, broadcast) = lock.withLock {
            let item = identity(for: key, timestamp: timestamp)
            let segment = TranscriptSegment(
                id: item.id,
                timestamp: item.timestamp,
                speaker: speaker,
                text: text,
                isFinal: isFinal
            )
            if isFinal { history[item.id] = segment }
            return (segment, segmentsBroadcast)
        }
        broadcast.send(segment)
    }

    static func normalizeSTTLanguage(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let primary = trimmed.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? trimmed
        return primary.lowercased()
    }
}
