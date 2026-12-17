import Foundation
import Testing
@testable import TocaiaCore

@Suite("AudioCaptureService resume reporting")
struct AudioResumeTests {
    @Test("LiveAudioCaptureService.resume() reports false when not running")
    func liveResumeFalseWhenStopped() async {
        let service = LiveAudioCaptureService()
        // Never started, so neither source can restart — resume must not lie.
        #expect(await service.resume() == false)
    }

    @Test("the default resume() reports success")
    func defaultResumeTrue() async {
        #expect(await StubAudioCaptureService().resume() == true)
    }
}

@Suite("Live capture health")
struct LiveAudioHealthTests {
    @Test("A partial restart identifies the failing source")
    func partialResume() {
        let systemOnly = LiveAudioHealth.activation(microphone: .microphoneDenied, system: nil, resuming: true)
        #expect(systemOnly.phase == .listening)
        #expect(systemOnly.microphoneError != nil)
        #expect(systemOnly.errors.count == 1)

        let micOnly = LiveAudioHealth.activation(microphone: nil, system: .ioProcFailed(-1), resuming: true)
        #expect(micOnly.phase == .listening)
        #expect(micOnly.systemError != nil)
        #expect(micOnly.errors.count == 1)
    }

    @Test("Failed starts and resumes have distinct states")
    func fullFailureAndRecovery() {
        let startup = LiveAudioHealth.activation(microphone: .microphoneDenied, system: .systemAudioDenied, resuming: false)
        #expect(startup.phase == .failed)
        let resume = LiveAudioHealth.activation(microphone: .microphoneDenied, system: .systemAudioDenied, resuming: true)
        #expect(resume.phase == .paused)
        #expect(resume.errors.count == 2)
        let healthy = LiveAudioHealth.activation(microphone: nil, system: nil, resuming: true)
        #expect(healthy.phase == .listening)
        #expect(healthy.errors.isEmpty)
    }

    @Test("Idle capture and unconfirmed STT are not reported as live")
    func telemetry() async {
        let service = LiveAudioCaptureService()
        let store = LiveDebugTelemetryStore(audioService: service, credentials: .inMemory(rawKey: ""))
        let pipeline = await store.pipelineStatus
        #expect(pipeline.first { $0.kind == .audio }?.detail == "Idle")
        store.recordSTT(source: "mic", event: .connected)
        #expect(await store.sttConnections.isEmpty)
        store.recordSTT(source: "mic", event: .ready)
        #expect(await store.sttConnections.count == 1)
        store.recordSTT(source: "mic", event: .disconnected)
        #expect(await store.sttConnections.isEmpty)
    }

    @Test("Latency measures each source's first text after a matching audio commit")
    func latency() async {
        let store = LiveDebugTelemetryStore(audioService: LiveAudioCaptureService(), credentials: .inMemory(rawKey: ""))
        let now = Date()
        store.beginSTTSession(language: "en-US")
        #expect(store.language == "en")
        store.recordSTT(source: "mic", event: .audioCommitted(itemID: "a", timestamp: now))
        store.recordSTT(source: "system", event: .partial(itemID: "a", text: "a", timestamp: now.addingTimeInterval(0.1)))
        #expect(await store.sttLatencyMS == 0)
        store.recordSTT(source: "mic", event: .partial(itemID: "a", text: "a", timestamp: now.addingTimeInterval(0.25)))
        store.recordSTT(source: "mic", event: .finalized(itemID: "a", text: "a", timestamp: now.addingTimeInterval(1)))
        #expect(await store.sttLatencyMS == 250)
        store.recordSTT(source: "mic", event: .error(message: "connection_failed"))
        store.beginSTTSession(language: nil)
        #expect(await store.sttLatencyMS == 0)
        #expect(await store.sttConnections.isEmpty)
    }
}
