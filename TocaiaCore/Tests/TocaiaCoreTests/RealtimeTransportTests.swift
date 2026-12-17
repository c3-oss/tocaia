import Foundation
import Testing
import os
@testable import TocaiaCore

@Suite("Realtime transport lifecycle")
struct RealtimeTransportTests {
    private typealias Client = OpenAIRealtimeTranscriptionClient

    @Test("A session creation event does not acknowledge the requested configuration")
    func waitsForConfiguration() async throws {
        let socket = TestSocket()
        let client = Client(config: .init(apiKey: "test", session: .init(), label: "mic")) { _ in socket }
        let events = client.events.subscribe()
        let ready = OSAllocatedUnfairLock(initialState: false)
        let observer = Task {
            for await event in events {
                if case .ready = event { ready.withLock { $0 = true } }
            }
        }
        defer { observer.cancel() }
        client.start()
        client.send(frame)
        socket.deliver(#"{"type":"session.created"}"#)
        try await wait { socket.received == 1 }
        #expect(socket.sent == 0)
        let readyAtCreation = ready.withLock { $0 }
        #expect(!readyAtCreation)
        socket.acknowledge()
        try await wait { ready.withLock { $0 } && socket.sent == 1 }
        await client.stop()
    }

    @Test("Queue overflow reports once per burst and rearms after recovery", arguments: [1, 50])
    func overflowBursts(blockAt: Int) async throws {
        let socket = TestSocket(blockAt: blockAt)
        let client = Client(config: .init(apiKey: "test", session: .init(), label: "mic")) { _ in socket }
        let events = client.events.subscribe()
        client.start()
        for _ in 0..<500 { client.send(frame) }
        socket.acknowledge()
        try await wait { socket.sent == blockAt }
        for _ in 0..<500 { client.send(frame) }
        socket.unblock()
        await client.stop()
        client.events.finish()
        var errors: [String] = []
        for await event in events {
            if case .error(let message) = event { errors.append(message) }
        }
        let expectedReports = blockAt == 1 ? 1 : 2
        #expect(errors == Array(repeating: "audio_queue_overflow", count: expectedReports))
        #expect(socket.sent == blockAt + 80)
    }

    @Test("Suspension invalidates queued audio even after resuming")
    func suspensionDropsQueue() async throws {
        let socket = TestSocket(blockAt: 1)
        let client = Client(config: .init(apiKey: "test", session: .init(), label: "mic")) { _ in socket }
        client.start()
        socket.acknowledge()
        for _ in 0..<10 { client.send(frame) }
        try await wait { socket.sent == 1 }
        let pending = try #require(client.beginSuspension())
        client.send(frame)
        socket.unblock()
        await pending.value
        client.resume()
        client.send(frame)
        await client.stop()
        #expect(socket.sent == 2)
        #expect(socket.commits == 1)
    }

    @Test("Suspension aborts a stuck audio send before returning")
    func suspensionAbortsSend() async throws {
        let socket = TestSocket(blockAt: 1)
        let client = Client(config: .init(apiKey: "test", session: .init(), label: "mic")) { _ in socket }
        client.start()
        socket.acknowledge()
        client.send(frame)
        try await wait { socket.sent == 1 }
        let pending = try #require(client.beginSuspension())
        await pending.value
        #expect(socket.closed)
        client.send(frame)
        #expect(socket.sent == 1)
        await client.stop()
    }

    @Test("The sender failing also tears down a blocked receiver")
    func senderFailureReconnects() async throws {
        let first = TestSocket(failSend: true)
        let second = TestSocket()
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        let client = Client(config: .init(apiKey: "test", session: .init(), label: "mic")) { _ in
            let attempt = attempts.withLock { $0 += 1; return $0 }
            return attempt == 1 ? first : second
        }
        client.start()
        first.acknowledge()
        client.send(frame)
        second.acknowledge()
        try await wait { second.received > 0 }
        client.send(frame)
        await client.stop()
        #expect(first.closed)
        #expect(second.sent == 1)
        #expect(second.closed)
    }

    @Test("A missing final ends the drain with a telemetry error")
    func boundedStop() async throws {
        let socket = TestSocket(ignoreCommit: true)
        let client = Client(
            config: .init(apiKey: "test", session: .init(), label: "mic"),
            drainTimeout: .milliseconds(80),
            socketFactory: { _ in socket }
        )
        let events = client.events.subscribe()
        client.start()
        socket.acknowledge()
        client.send(frame)
        try await wait { socket.sent == 1 }
        await client.stop()
        client.events.finish()
        var errors: [String] = []
        for await event in events {
            if case .error(let message) = event { errors.append(message) }
        }
        #expect(errors.contains("transcription_drain_timeout"))
        #expect(socket.closed)
    }

    @Test("Stop delivers both committed turns and earlier pending items before closing the stream")
    func stopDrainsFinals() async throws {
        let mic = TestSocket(ignoreCommit: true)
        let system = TestSocket()
        let source = TestAudio()
        let service = RealtimeTranscriptService(credentials: .inMemory(rawKey: "test"), audioService: source) { config in
            Client(config: config) { _ in config.label == "mic" ? mic : system }
        }
        let stream = service.stream()
        service.start(meetingID: UUID())
        mic.acknowledge()
        system.acknowledge()
        mic.deliver(#"{"type":"input_audio_buffer.committed","item_id":"prior"}"#)
        source.mic.continuation.yield(frame)
        source.system.continuation.yield(frame)
        try await wait { mic.sent == 1 && system.sent == 1 && mic.received >= 2 }
        let stopping = Task { await service.stop() }
        try await wait { mic.commits == 1 }
        mic.deliver(#"{"type":"input_audio_buffer.committed","item_id":"last"}"#)
        mic.final("last")
        mic.final("prior")
        await stopping.value
        var finals: [TranscriptSegment] = []
        for await segment in stream where segment.isFinal { finals.append(segment) }
        #expect(finals.count == 3)
        #expect(Set(finals.map(\.id)).count == 3)
        let backlog = await service.backlog
        #expect(backlog.count == 3)
        #expect(backlog.filter { $0.speaker == .me }.map(\.text) == ["prior", "last"])
    }

    @Test("A VAD response racing the manual commit leaves time for the last final")
    func stopHandlesLateVAD() async throws {
        let socket = TestSocket(ignoreCommit: true)
        let client = Client(config: .init(apiKey: "test", session: .init(), label: "mic")) { _ in socket }
        let events = client.events.subscribe()
        client.start()
        socket.acknowledge()
        client.send(frame)
        try await wait { socket.sent == 1 }
        let stopping = Task { await client.stop() }
        try await wait { socket.commits == 1 }
        socket.deliver(#"{"type":"input_audio_buffer.committed","item_id":"vad"}"#)
        socket.final("vad")
        try await wait { socket.received >= 3 }
        try await Task.sleep(for: .milliseconds(30))
        socket.deliver(#"{"type":"input_audio_buffer.committed","item_id":"manual"}"#)
        socket.final("manual")
        await stopping.value
        client.events.finish()
        var finals: [String] = []
        for await event in events {
            if case .finalized(let id, _, _) = event { finals.append(id) }
        }
        #expect(finals == ["vad", "manual"])
    }

    @Test("A slow subscriber receives all finals across key rotation and a new meeting starts empty")
    func fullHistory() async throws {
        let first = TestSocket()
        let next = TestSocket()
        let count = OSAllocatedUnfairLock(initialState: 0)
        let service = RealtimeTranscriptService(credentials: .inMemory(rawKey: "test"), audioService: TestAudio()) { config in
            let socket = config.label == "mic" ? count.withLock { counter in
                counter += 1
                return counter == 1 ? first : next
            } : TestSocket()
            return Client(config: config) { _ in socket }
        }
        let id = UUID()
        let stream = service.stream()
        service.start(meetingID: id)
        first.acknowledge()
        for i in 0..<501 { first.final("part-\(i)") }
        try await wait { await service.backlog.count == 501 }
        await service.disconnect()
        service.start(meetingID: id)
        next.acknowledge()
        next.final("part-0")
        try await wait { await service.backlog.count == 502 }
        await service.stop()
        var received = 0
        for await _ in stream { received += 1 }
        #expect(received == 502)
        service.start(meetingID: UUID())
        #expect(await service.backlog.isEmpty)
        await service.stop()
    }

    private var frame: PCMFrame { PCMFrame(samples: Data(count: 960), frameCount: 480) }

    private func wait(until condition: () async -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw URLError(.timedOut)
    }
}

private final class TestAudio: AudioCaptureService {
    let mic = AsyncStream<PCMFrame>.makeStream()
    let system = AsyncStream<PCMFrame>.makeStream()
    var sources: [AudioSource] { [] }
    func start() async throws {}
    func stop() async {}
    func levels() -> AsyncStream<AudioLevel> { AsyncStream { $0.finish() } }
    func microphoneFrames() -> AsyncStream<PCMFrame> { mic.stream }
    func systemAudioFrames() -> AsyncStream<PCMFrame> { system.stream }
}

private final class TestSocket: RealtimeSocket {
    typealias Message = URLSessionWebSocketTask.Message
    private let inbound = AsyncStream<Message>.makeStream()
    private let gate = AsyncStream<Void>.makeStream()
    private let sentCount = OSAllocatedUnfairLock(initialState: 0)
    private let receivedCount = OSAllocatedUnfairLock(initialState: 0)
    private let commitCount = OSAllocatedUnfairLock(initialState: 0)
    private let cancelled = OSAllocatedUnfairLock(initialState: false)
    private let blockAt: Int?
    private let failSend: Bool
    private let ignoreCommit: Bool

    init(blockAt: Int? = nil, failSend: Bool = false, ignoreCommit: Bool = false) {
        self.blockAt = blockAt
        self.failSend = failSend
        self.ignoreCommit = ignoreCommit
    }

    var sent: Int { sentCount.withLock { $0 } }
    var received: Int { receivedCount.withLock { $0 } }
    var commits: Int { commitCount.withLock { $0 } }
    var closed: Bool { cancelled.withLock { $0 } }

    func resume() {}
    func unblock() { gate.continuation.finish() }

    func cancel() { cancel(with: .goingAway, reason: nil) }

    func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        cancelled.withLock { $0 = true }
        inbound.continuation.finish()
        unblock()
    }

    func deliver(_ json: String) { inbound.continuation.yield(.string(json)) }
    func acknowledge() { deliver(#"{"type":"session.updated"}"#) }
    func final(_ id: String) {
        deliver(#"{"type":"conversation.item.input_audio_transcription.completed","item_id":"\#(id)","transcript":"\#(id)"}"#)
    }

    func send(_ message: Message) async throws {
        guard case .string(let payload) = message else { return }
        if payload.contains("input_audio_buffer.append") {
            sentCount.withLock { $0 += 1 }
            if failSend { throw URLError(.networkConnectionLost) }
            if sent == blockAt { for await _ in gate.stream {} }
        } else if payload.contains("input_audio_buffer.commit") {
            commitCount.withLock { $0 += 1 }
            if !ignoreCommit {
                deliver(#"{"type":"input_audio_buffer.committed","item_id":"last"}"#)
                final("last")
            }
        }
    }

    func receive() async throws -> Message {
        for await event in inbound.stream {
            receivedCount.withLock { $0 += 1 }
            return event
        }
        throw CancellationError()
    }
}
