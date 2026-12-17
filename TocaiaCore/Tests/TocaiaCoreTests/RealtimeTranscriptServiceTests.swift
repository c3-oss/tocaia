import Foundation
import Testing
@testable import TocaiaCore

@Suite("RealtimeTranscriptService")
struct RealtimeTranscriptServiceTests {
    private static func keylessCredentials() -> OpenAICredentials {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tocaia-stt-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("config.json")
        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        return OpenAICredentials(store: store)
    }

    @Test("missing key surfaces through telemetry, not a fabricated segment")
    func missingKeyRoutesToTelemetry() async {
        let captured = TelemetryBox()
        let service = RealtimeTranscriptService(
            credentials: Self.keylessCredentials(),
            audioService: StubAudioCaptureService(),
            telemetryHook: { source, event in captured.record(source: source, event: event) }
        )

        // Fail the test if any transcript segment is broadcast.
        let segmentSeen = SegmentBox()
        let subscriber = Task {
            for await segment in service.stream() {
                segmentSeen.mark(segment)
            }
        }

        service.start(meetingID: UUID(), language: "pt-BR")
        try? await Task.sleep(nanoseconds: 100_000_000)
        subscriber.cancel()

        #expect(segmentSeen.count == 0, "no transcript segment should be broadcast for a missing key")
        #expect(captured.errors.contains("openai_key_missing"))
    }
}

private final class TelemetryBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _errors: [String] = []
    var errors: [String] { lock.withLock { _errors } }
    func record(source: String, event: RealtimeTranscriptEvent) {
        if case .error(let message) = event {
            lock.withLock { _errors.append(message) }
        }
    }
}

private final class SegmentBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _count = 0
    var count: Int { lock.withLock { _count } }
    func mark(_ segment: TranscriptSegment) { lock.withLock { _count += 1 } }
}
