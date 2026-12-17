import Foundation
import os

protocol RealtimeSocket: Sendable {
    func resume()
    func send(_ message: URLSessionWebSocketTask.Message) async throws
    func receive() async throws -> URLSessionWebSocketTask.Message
    func cancel()
    func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?)
}

extension URLSessionWebSocketTask: RealtimeSocket {}

public final class OpenAIRealtimeTranscriptionClient: @unchecked Sendable {
    public struct ClientConfig: Sendable {
        public let apiKey: String
        public let session: RealtimeSessionConfig
        public let label: String  // "mic" | "system"

        public init(apiKey: String, session: RealtimeSessionConfig, label: String) {
            self.apiKey = apiKey
            self.session = session
            self.label = label
        }
    }

    public enum ConnectionState: Sendable {
        case idle
        case connecting
        case connected
        case reconnecting(attempt: Int)
        case failed(String)
        case closed
    }

    private struct QueuedFrame: Sendable {
        let frame: PCMFrame
        let generation: UInt64
    }

    private final class Connection: Sendable {
        struct Status {
            var hasAudio = false
            var overflowReported = false
            var commitRequested = false
            var sending = false
            var sendBarrier: Broadcast<Void>?
            var closed = false
        }

        static let queueCapacity = 80
        let socket: any RealtimeSocket
        let frames = AsyncStream<QueuedFrame>.makeStream(bufferingPolicy: .bufferingNewest(Connection.queueCapacity))
        let done = AsyncStream<Void>.makeStream()
        let status = OSAllocatedUnfairLock(initialState: Status())

        init(socket: any RealtimeSocket) {
            self.socket = socket
        }

        func reserveSend() -> Bool {
            status.withLock {
                guard !$0.closed else { return false }
                $0.sending = true
                return true
            }
        }

        func finishSend() {
            let barrier = status.withLock {
                $0.sending = false
                let barrier = $0.sendBarrier
                $0.sendBarrier = nil
                return barrier
            }
            barrier?.finish()
        }

        func awaitSend(timeout: Duration) -> Task<Void, Never>? {
            let pending = status.withLock { state -> AsyncStream<Void>? in
                guard state.sending else { return nil }
                let signal = state.sendBarrier ?? Broadcast<Void>()
                state.sendBarrier = signal
                return signal.subscribe()
            }
            guard let pending else { return nil }
            return Task {
                let deadline = Task {
                    do { try await Task.sleep(for: timeout) } catch { return }
                    close(abort: true)
                }
                for await _ in pending {}
                deadline.cancel()
            }
        }

        func close(abort: Bool = false) {
            let alreadyClosed = status.withLock {
                let previous = $0.closed
                $0.closed = true
                return previous
            }
            guard !alreadyClosed else { return }
            frames.continuation.finish()
            if abort {
                socket.cancel()
            } else {
                socket.cancel(with: .normalClosure, reason: nil)
            }
            finishSend()
            done.continuation.finish()
        }
    }

    typealias SocketFactory = @Sendable (URLRequest) -> any RealtimeSocket

    private let config: ClientConfig
    private let socketFactory: SocketFactory
    private let drainTimeout: Duration
    private let lock = OSAllocatedUnfairLock()
    private var connection: Connection?
    private var supervisorTask: Task<Void, Never>?
    private var connectionState: ConnectionState = .idle
    private var suspended = false
    private var stopping = false
    private var generation: UInt64 = 0

    public let events = Broadcast<RealtimeTranscriptEvent>()
    public let state = Broadcast<ConnectionState>()

    public convenience init(config: ClientConfig, urlSession: URLSession = .shared) {
        self.init(config: config, socketFactory: { urlSession.webSocketTask(with: $0) })
    }

    init(config: ClientConfig, drainTimeout: Duration = .seconds(3), socketFactory: @escaping SocketFactory) {
        self.config = config
        self.socketFactory = socketFactory
        self.drainTimeout = drainTimeout
    }

    public var currentState: ConnectionState {
        lock.withLock { connectionState }
    }

    public func send(_ frame: PCMFrame) {
        let reportOverflow = lock.withLock {
            guard !suspended, !stopping, let connection else { return false }
            let queued = QueuedFrame(frame: frame, generation: generation)
            return connection.status.withLock { status in
                guard !status.closed else { return false }
                status.hasAudio = true
                switch connection.frames.continuation.yield(queued) {
                case .dropped where !status.overflowReported:
                    status.overflowReported = true
                    return true
                case .enqueued(let remaining) where remaining >= Connection.queueCapacity / 2:
                    status.overflowReported = false
                default:
                    break
                }
                return false
            }
        }
        if reportOverflow { events.send(.error(message: "audio_queue_overflow")) }
    }

    func beginSuspension() -> Task<Void, Never>? {
        lock.withLock {
            suspended = true
            generation &+= 1
            return connection?.awaitSend(timeout: .milliseconds(500))
        }
    }

    func resume() {
        lock.withLock { suspended = false }
    }

    public func start() {
        lock.withLock {
            guard supervisorTask == nil else { return }
            suspended = false
            stopping = false
            connection = makeConnection()
            supervisorTask = Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else { return }
                await self.supervise()
            }
        }
    }

    public func stop() async {
        let current = lock.withLock {
            stopping = true
            return connection
        }
        if let current {
            current.frames.continuation.finish()
            if current.status.withLock({ $0.hasAudio }) {
                let deadline = Task { [drainTimeout, events] in
                    do { try await Task.sleep(for: drainTimeout) } catch { return }
                    events.send(.error(message: "transcription_drain_timeout"))
                    current.close(abort: true)
                }
                for await _ in current.done.stream {}
                deadline.cancel()
            }
            current.close()
        }
        lock.withLock {
            supervisorTask?.cancel()
            supervisorTask = nil
            connection = nil
            connectionState = .closed
        }
        if current != nil { events.send(.disconnected) }
        state.send(.closed)
    }

    static let maxReconnectAttempts = 20
    static let healthyConnectionSeconds: TimeInterval = 30

    struct ReconnectStep {
        let attempt: Int
        let giveUp: Bool
        let backoffMillis: Int
    }

    /// Cap the backoff exponent independently of the retry count.
    static func reconnectStep(afterAttempt attempt: Int) -> ReconnectStep {
        let next = attempt + 1
        if next >= maxReconnectAttempts {
            return ReconnectStep(attempt: next, giveUp: true, backoffMillis: 0)
        }
        let backoff = min(8_000, 250 * (1 << min(next, 8)))
        return ReconnectStep(attempt: next, giveUp: false, backoffMillis: backoff)
    }

    private func makeConnection() -> Connection {
        let url = URL(string: "wss://api.openai.com/v1/realtime?intent=transcription")!
        var request = URLRequest(url: url)
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        return Connection(socket: socketFactory(request))
    }

    private func supervise() async {
        var attempt = 0
        while !Task.isCancelled {
            guard let current = lock.withLock({ connection }) else { return }
            let startedAt = Date()
            setState(attempt == 0 ? .connecting : .reconnecting(attempt: attempt))
            do {
                try await openOnce(current)
            } catch {
                if !Task.isCancelled && !lock.withLock({ stopping }) {
                    let message = "\(config.label): connection_failed"
                    setState(.failed(message))
                    events.send(.error(message: message))
                }
            }
            current.close()
            guard !Task.isCancelled, !lock.withLock({ stopping }) else { return }
            events.send(.disconnected)
            if Date().timeIntervalSince(startedAt) >= Self.healthyConnectionSeconds {
                attempt = 0
            }
            let step = Self.reconnectStep(afterAttempt: attempt)
            attempt = step.attempt
            if step.giveUp {
                let message = "\(config.label): reconnect_limit"
                setState(.failed(message))
                events.send(.error(message: message))
                return
            }
            lock.withLock {
                if !stopping && connection === current {
                    connection = makeConnection()
                }
            }
            try? await Task.sleep(for: .milliseconds(step.backoffMillis))
        }
    }

    private func openOnce(_ current: Connection) async throws {
        let socket = current.socket
        socket.resume()
        let configText = try RealtimeClientEvents.sessionUpdate(config: config.session)
        try await socket.send(.string(configText))
        try Task.checkCancellation()
        setState(.connected)
        events.send(.connected)

        var sender: Task<Void, Never>?
        var quietPeriod: Task<Void, Never>?
        defer {
            sender?.cancel()
            quietPeriod?.cancel()
        }
        var pendingTexts: [String: String] = [:]
        var pendingItems: Set<String> = []
        var completedItems: Set<String> = []
        var commitAcknowledged = false
        while !Task.isCancelled {
            let message = try await socket.receive()
            try Task.checkCancellation()
            let data: Data
            switch message {
            case .data(let d): data = d
            case .string(let s): data = Data(s.utf8)
            @unknown default: continue
            }
            switch RealtimeServerEvent.decode(data) {
            case .sessionCreated, .unknown:
                continue
            case .sessionUpdated:
                if sender == nil {
                    sender = Task { [weak self] in
                        guard let self else { return }
                        await self.runSender(current)
                    }
                }
                events.send(.ready)
            case .audioCommitted(let id):
                if !completedItems.contains(id) { pendingItems.insert(id) }
                events.send(.audioCommitted(itemID: id, timestamp: .now))
                if current.status.withLock({ $0.commitRequested }) { commitAcknowledged = true }
            case .transcriptionDelta(let id, let delta):
                guard !completedItems.contains(id) else { continue }
                pendingItems.insert(id)
                let updated = (pendingTexts[id] ?? "") + delta
                pendingTexts[id] = updated
                events.send(.partial(itemID: id, text: updated, timestamp: .now))
            case .transcriptionCompleted(let id, let transcript):
                pendingTexts.removeValue(forKey: id)
                pendingItems.remove(id)
                completedItems.insert(id)
                events.send(.finalized(itemID: id, text: transcript, timestamp: .now))
            case .transcriptionFailed(let id):
                pendingTexts.removeValue(forKey: id)
                pendingItems.remove(id)
                completedItems.insert(id)
                events.send(.error(message: "transcription_failed"))
            case .error(_, let code):
                if current.status.withLock({ $0.commitRequested }) && code == "input_audio_buffer_commit_empty" {
                    commitAcknowledged = true
                } else {
                    events.send(.error(message: "\(config.label): \(code ?? "realtime_error")"))
                    if sender == nil { return }
                }
            }
            // A VAD commit in flight can arrive before the manual commit acknowledgment.
            quietPeriod?.cancel()
            if commitAcknowledged && pendingItems.isEmpty {
                quietPeriod = Task {
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                    current.close()
                }
            }
        }
    }

    private func runSender(_ current: Connection) async {
        do {
            var sentAudio = false
            for await queued in current.frames.stream {
                try Task.checkCancellation()
                let payload = try RealtimeClientEvents.appendAudio(base64: queued.frame.samples.base64EncodedString())
                guard lock.withLock({
                    !suspended && generation == queued.generation && connection === current && current.reserveSend()
                }) else {
                    continue
                }
                defer { current.finishSend() }
                try await current.socket.send(.string(payload))
                sentAudio = true
            }
            try Task.checkCancellation()
            guard sentAudio else {
                current.close()
                return
            }
            let canCommit = current.status.withLock {
                guard !$0.closed else { return false }
                $0.commitRequested = true
                return true
            }
            guard canCommit else { return }
            try await current.socket.send(.string(RealtimeClientEvents.commit()))
        } catch {
            if !Task.isCancelled {
                events.send(.error(message: "\(config.label): send_failed"))
                current.close()
            }
        }
    }

    private func setState(_ new: ConnectionState) {
        lock.withLock {
            guard !Task.isCancelled, connection != nil else { return }
            connectionState = new
            state.send(new)
        }
    }
}

public enum RealtimeTranscriptEvent: Sendable {
    case connected
    case ready
    case audioCommitted(itemID: String, timestamp: Date)
    case partial(itemID: String, text: String, timestamp: Date)
    case finalized(itemID: String, text: String, timestamp: Date)
    case error(message: String)
    case disconnected
}

public enum RealtimeClientError: Error, Sendable, CustomStringConvertible {
    case invalidURL
    case missingAPIKey

    public var description: String {
        switch self {
        case .invalidURL: return "Invalid Realtime URL."
        case .missingAPIKey: return "OpenAI API key not configured."
        }
    }
}
