import Foundation
import os
import Testing
import TocaiaCore
@testable import TocaiaUI

@MainActor
@Suite("Meeting transitions and persistence")
struct MeetingTransitionTests {
    private let audio = ControlledAudio()
    private let transcript = ControlledTranscript()
    private let suggestions = ControlledSuggestions()
    private let store = RecordingMeetingStore(log: OrderLog())
    private let capture = ControlledCapture()

    private func makeApp(isStubMode: Bool = true, storageIsVolatile: Bool = false) -> AppState {
        AppState(
            audio: audio,
            transcript: transcript,
            suggestions: suggestions,
            meetings: store,
            telemetry: StubDebugTelemetryStore(),
            permissions: StubPermissionStore(),
            screenshotCapture: capture,
            visionEnabled: { true },
            storageIsVolatile: storageIsVolatile,
            isStubMode: isStubMode
        )
    }

    @Test func shutdownJoinsStopAndRejectsLateReconnect() async throws {
        let gate = Gate()
        store.beforeCaptureEnd = { await gate.wait() }
        let app = makeApp()
        await app.startMeeting(title: "A")
        let stop = Task { await app.stopMeeting() }
        try await eventually { gate.entered }
        try app.saveOpenAIKey("synthetic")
        let release = Task {
            try? await Task.sleep(for: .milliseconds(50))
            gate.open = true
        }
        await app.shutdown()
        #expect(gate.open)
        #expect(app.activeMeeting == nil)
        #expect(app.captureState == .idle)
        await release.value
        await stop.value
        #expect(transcript.starts == 1)
    }

    @Test func stopReleasesDeviceBeforeKeyRotationFinishes() async throws {
        let gate = Gate()
        transcript.beforeDisconnect = { await gate.wait() }
        let app = makeApp()
        await app.startMeeting(title: "A")
        try app.saveOpenAIKey("synthetic")
        try await eventually { gate.entered }
        let stop = Task { await app.stopMeeting() }
        try await eventually { audio.stops == 1 }
        #expect(transcript.disconnects == 0)
        gate.open = true
        await stop.value
        #expect(transcript.disconnects == 1)
        #expect(transcript.starts == 1)
        #expect(app.captureState == .idle)
    }

    @Test func localAndExternalKeyChangesReconnectOnlyOnce() async throws {
        let app = makeApp(isStubMode: false)
        try app.saveOpenAIKey("initial")
        app.bootstrap()
        await app.startMeeting(title: "A")
        try app.saveOpenAIKey("synthetic")
        try await eventually { transcript.starts == 2 }
        try app.configStore.update { $0.credentials.openAIAPIKey = "replacement" }
        try await eventually { transcript.starts == 3 }
        try app.configStore.update { $0.ui.language = "es-AR" }
        try await eventually { app.currentLocale == Locale(identifier: "es-AR") }
        try app.configStore.update { $0.credentials.openAIAPIKey = nil }
        try await eventually { transcript.disconnects == 3 && !app.openAIConfigured }
        #expect(app.captureState == .paused)
        #expect(audio.pauses == 1)
        await app.shutdown()
        #expect(transcript.disconnects == 3)
        #expect(transcript.starts == 3)
    }

    @Test func liveCaptureNeedsAKeyAndExplicitResumeAfterRemoval() async throws {
        let app = makeApp(isStubMode: false)
        await app.startMeeting(title: "Missing key")
        #expect(app.lastStartError != nil)
        #expect(audio.starts == 0)
        try app.saveOpenAIKey("synthetic")
        await app.startMeeting(title: "A")
        try app.saveOpenAIKey("replacement")
        try await eventually { transcript.starts == 2 }
        #expect(audio.pauses == 0)
        try app.removeOpenAIKey()
        try await eventually { app.captureState == .paused && transcript.disconnects == 2 }
        #expect(audio.pauses == 1)
        app.togglePause()
        try app.saveOpenAIKey("new")
        try await Task.sleep(for: .milliseconds(50))
        #expect(app.captureState == .paused)
        #expect(audio.resumes == 0)
        #expect(transcript.starts == 2)
        app.togglePause()
        try await eventually { app.captureState == .listening }
        #expect(audio.resumes == 1)
        #expect(transcript.starts == 3)
        await app.stopMeeting()
    }

    @Test func revocationDuringKeyRotationPausesDeviceBeforeSocketDrain() async throws {
        let gate = Gate()
        transcript.beforeDisconnect = { await gate.wait() }
        let app = makeApp(isStubMode: false)
        try app.saveOpenAIKey("synthetic")
        await app.startMeeting(title: "A")
        try app.saveOpenAIKey("replacement")
        try await eventually { gate.entered }
        try app.removeOpenAIKey()
        try await eventually { app.captureState == .paused }
        #expect(audio.pauses == 1)
        #expect(transcript.disconnects == 0)
        gate.open = true
        await app.stopMeeting()
        #expect(transcript.starts == 1)
    }

    @Test func revocationDuringStartRollsBackEvenIfKeyIsRestored() async throws {
        let gate = Gate()
        audio.beforeStart = { await gate.wait() }
        let app = makeApp(isStubMode: false)
        try app.saveOpenAIKey("synthetic")
        let start = Task { await app.startMeeting(title: "A") }
        try await eventually { gate.entered }
        try app.removeOpenAIKey()
        try app.saveOpenAIKey("new")
        gate.open = true
        await start.value
        #expect(audio.stops == 1)
        #expect(transcript.starts == 0)
        #expect(app.activeOrStartingMeetingID == nil)
        #expect(app.captureState == .idle)
    }

    @Test func revocationDuringResumePreventsConsumersFromRestarting() async throws {
        let gate = Gate()
        audio.beforeResume = { await gate.wait() }
        let app = makeApp(isStubMode: false)
        try app.saveOpenAIKey("synthetic")
        await app.startMeeting(title: "A")
        app.togglePause()
        try await eventually { app.captureState == .paused }
        app.togglePause()
        try await eventually { gate.entered }
        try app.removeOpenAIKey()
        try app.saveOpenAIKey("new")
        gate.open = true
        try await eventually { audio.pauses == 2 }
        #expect(app.captureState == .paused)
        #expect(transcript.resumes == 0)
        #expect(suggestions.resumes == 0)
        await app.stopMeeting()
    }

    @Test func shutdownDuringStartRollsBack() async throws {
        let gate = Gate()
        audio.beforeStart = { await gate.wait() }
        let app = makeApp()
        let starting = Task { await app.startMeeting(title: "A") }
        try await eventually { gate.entered }
        let id = try #require(app.activeOrStartingMeetingID)
        await #expect(throws: MeetingStoreError.activeMeeting) { try await app.deleteMeeting(id: id) }
        let release = Task {
            try? await Task.sleep(for: .milliseconds(50))
            gate.open = true
        }
        await app.shutdown()
        await starting.value
        await release.value
        #expect(audio.stops == 1)
        #expect(transcript.starts == 0)
        #expect(app.activeOrStartingMeetingID == nil)
    }

    @Test func failedResumeKeepsConsumersSuspended() async throws {
        audio.succeeds = false
        let app = makeApp()
        await app.startMeeting(title: "A")
        app.togglePause()
        try await eventually { app.captureState == .paused }
        app.togglePause()
        try await eventually { app.resumeFailed }
        #expect(audio.resumes == 1)
        #expect(app.captureState == .paused)
        #expect(transcript.resumes == 0)
        #expect(suggestions.resumes == 0)
        audio.succeeds = true
        app.togglePause()
        try await eventually { app.captureState == .listening }
        #expect(!app.resumeFailed)
        await app.stopMeeting()
    }

    @Test func delayedResumeCannotPublishAfterStop() async throws {
        let gate = Gate()
        audio.beforeResume = { await gate.wait() }
        let app = makeApp()
        await app.startMeeting(title: "A")
        app.togglePause()
        try await eventually { app.captureState == .paused }
        app.togglePause()
        try await eventually { gate.entered }
        let release = Task {
            try? await Task.sleep(for: .milliseconds(50))
            gate.open = true
        }
        await app.stopMeeting()
        await release.value
        #expect(app.activeMeeting == nil)
        #expect(app.captureState == .idle)
        #expect(transcript.resumes == 0)
        #expect(suggestions.resumes == 0)
    }

    @Test func pausingDisablesVisionAndDefersReconnect() async throws {
        let app = makeApp()
        await app.startMeeting(title: "A")
        app.togglePause()
        try await eventually { app.captureState == .paused }
        try app.saveOpenAIKey("synthetic")
        try await eventually { transcript.disconnects == 1 }
        #expect(transcript.starts == 1)
        transcript.emit("See my screen")
        try await eventually { store.segments.count == 1 }
        #expect(capture.calls == 0)
        app.togglePause()
        try await eventually { app.captureState == .listening }
        #expect(transcript.starts == 2)
        transcript.emit("See my screen")
        try await eventually { store.screenshots.count == 1 }
        #expect(capture.calls == 1)
        await app.stopMeeting()
    }

    @Test func cancelledCaptureDiscardsItsArtifact() async throws {
        let gate = Gate()
        capture.beforeReturning = { await gate.wait() }
        let app = makeApp()
        await app.startMeeting(title: "A")
        transcript.emit("See my screen")
        try await eventually { gate.entered }
        app.togglePause()
        try await eventually { app.captureState == .paused }
        gate.open = true
        await app.stopMeeting()
        #expect(capture.discards == 1)
        #expect(store.screenshots.isEmpty)
    }

    @Test func meetingLinksStayWithTheirOriginalSession() async throws {
        let app = makeApp()
        let url = try #require(URL(string: "https://example.org/meeting"))
        let mention = LinkExtractor.mention(from: url, sourceLabel: "MCP · docs.search")
        await app.startMeeting(title: "A")
        let firstID = try #require(app.activeMeeting?.id)
        let first = try #require(suggestions.linkReceiver)
        await first([mention])
        app.togglePause()
        try await eventually { app.captureState == .paused }
        await first([mention])
        await app.stopMeeting()

        app.transcript = ControlledTranscript()
        await app.startMeeting(title: "B")
        let secondID = try #require(app.activeMeeting?.id)
        let second = try #require(suggestions.linkReceiver)
        await first([mention])
        await second([mention])
        await app.stopMeeting()
        #expect(store.links.map { $0.meetingID } == [firstID, secondID])
        #expect(store.links.first?.mention.url == url)
    }

    @Test func feedbackIsBoundToTheActiveMeetingAndFlushedOnStop() async throws {
        let app = makeApp()
        let old = Suggestion(origin: .llm, title: "Old", body: "Idle", timestamp: .distantPast)
        app.markSuggestionUseful(old)
        await app.startMeeting(title: "A")
        let meetingID = try #require(app.activeMeeting?.id)
        app.markSuggestionUseful(old)
        let current = Suggestion(origin: .llm, title: "Current", body: "Active")
        app.markSuggestionUseful(current)
        await app.stopMeeting()
        let digest = await app.suggestionFeedback.acceptedSuggestionDigest(limit: 5)
        #expect(digest.accepted.count == 1)
        #expect(digest.accepted.first?.meetingID == meetingID)
        #expect(digest.accepted.first?.suggestionID == current.id)
    }

    @Test func failedWritesSetWarningAndDiscardCapture() async throws {
        store.failWrites = true
        let app = makeApp()
        await app.startMeeting(title: "A")
        transcript.emit("See my screen")
        try await eventually { capture.discards == 1 }
        await app.stopMeeting()
        #expect(app.storageDegraded)
        #expect(store.screenshots.isEmpty)
    }

    @Test func screenshotIOFailureSetsStorageWarning() async throws {
        capture.error = .ioFailed("fixture")
        let app = makeApp()
        await app.startMeeting(title: "A")
        transcript.emit("See my screen")
        try await eventually { app.storageDegraded }
        await app.stopMeeting()
        #expect(capture.discards == 0)
        #expect(store.screenshots.isEmpty)
    }

    @Test func recoveryRestoresMissingFinalBeforeClearingWarning() async throws {
        let app = makeApp()
        await app.startMeeting(title: "A")
        let id = UUID()
        store.failWrites = true
        transcript.emit("First", id: id)
        try await eventually { app.storageDegraded }
        store.failWrites = false
        transcript.emit("Recovered")
        try await eventually { !app.storageDegraded }
        #expect(store.segments.first { $0.id == id }?.text == "First")
        await app.stopMeeting()
        #expect(store.segments.map(\.text).sorted() == ["First", "Recovered"])
    }

    @Test func drainRetriesOnlyTheLatestFailedFinalForEachID() async throws {
        let app = makeApp()
        var writes = 0
        store.beforeAppend = { [weak store] in
            writes += 1
            store?.failWrites = writes <= 2
        }
        await app.startMeeting(title: "A")
        let id = UUID()
        transcript.emit("First", id: id)
        transcript.emit("Corrected", id: id)
        await app.stopMeeting()
        #expect(writes == 3)
        #expect(store.segments.map(\.text) == ["Corrected"])
        #expect(!app.storageDegraded)
    }

    @Test func correctedFinalSupersedesItsFailedVersion() async throws {
        let app = makeApp()
        await app.startMeeting(title: "A")
        let id = UUID()
        store.failWrites = true
        transcript.emit("First", id: id)
        try await eventually { app.storageDegraded }
        store.failWrites = false
        transcript.emit("Corrected", id: id)
        await app.stopMeeting()
        #expect(store.segments.map(\.text) == ["Corrected"])
        #expect(!app.storageDegraded)
    }

    @Test func permanentFailureKeepsWarningAndLimitsRetries() async throws {
        let app = makeApp()
        var writes = 0
        store.beforeAppend = { [weak store] in
            writes += 1
            store?.failWrites = writes != 2
        }
        await app.startMeeting(title: "A")
        transcript.emit("Missing")
        try await eventually { app.storageDegraded }
        transcript.emit("Saved")
        try await eventually { writes == 3 }
        #expect(app.storageDegraded)
        await app.stopMeeting()
        #expect(writes == 4)
        #expect(store.segments.map(\.text) == ["Saved"])
        #expect(app.storageDegraded)
    }

    @Test func volatileStorageRemainsDegradedAfterSuccessfulWrites() async throws {
        let app = makeApp(storageIsVolatile: true)
        await app.startMeeting(title: "A")
        transcript.emit("Temporary")
        await app.stopMeeting()
        #expect(store.segments.count == 1)
        #expect(app.storageIsVolatile)
        #expect(app.storageDegraded)
    }

    @Test func pauseFlushesCoalescedPartialsAndStopDrainsFinal() async throws {
        let gate = Gate()
        store.beforeAppend = { await gate.wait() }
        let app = makeApp()
        await app.startMeeting(title: "A")
        let id = UUID()
        for n in 1...10 {
            transcript.emit("Partial \(n)", id: id, final: false)
        }
        transcript.emit("Barrier")
        try await eventually { gate.entered }
        app.togglePause()
        try await eventually { app.captureState == .paused }
        transcript.emit("Corrected", id: id)
        let release = Task {
            try? await Task.sleep(for: .milliseconds(50))
            gate.open = true
        }
        await app.stopMeeting()
        await release.value
        #expect(store.segments.map(\.text) == ["Barrier", "Partial 10", "Corrected"])
    }
}

@MainActor
func eventually(_ predicate: @MainActor () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(3)
    while !predicate(), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(5))
    }
    try #require(predicate())
}

@MainActor
private final class Gate {
    var entered = false
    var open = false

    func wait() async {
        entered = true
        try? await eventually { open || Task.isCancelled }
    }
}

@MainActor
private final class ControlledAudio: AudioCaptureService {
    var starts = 0
    var pauses = 0
    var resumes = 0
    var stops = 0
    var succeeds = true
    var beforeResume: () async -> Void = {}
    var beforeStart: () async -> Void = {}
    var sources: [AudioSource] { [] }
    nonisolated func levels() -> AsyncStream<AudioLevel> { AsyncStream { $0.finish() } }
    func start() async throws {
        starts += 1
        await beforeStart()
    }
    func stop() async { stops += 1 }
    func pause() async { pauses += 1 }
    func resume() async -> Bool {
        resumes += 1
        await beforeResume()
        return succeeds
    }
}

@MainActor
private final class ControlledTranscript: TranscriptService {
    private let startCount = OSAllocatedUnfairLock(initialState: 0)
    private let channel = AsyncStream<TranscriptSegment>.makeStream()
    var starts: Int { startCount.withLock { $0 } }
    var resumes = 0
    var disconnects = 0
    var beforeDisconnect: () async -> Void = {}
    let finishesStreamOnStop = true
    var backlog: [TranscriptSegment] { [] }
    nonisolated func stream() -> AsyncStream<TranscriptSegment> { channel.stream }
    nonisolated func start(meetingID: Meeting.ID?, language: String?) {
        startCount.withLock { $0 += 1 }
    }
    func emit(_ text: String, id: UUID = UUID(), final: Bool = true) {
        channel.continuation.yield(.init(id: id, timestamp: .now, speaker: .me, text: text, isFinal: final))
    }
    func resume() async { resumes += 1 }
    func disconnect() async {
        await beforeDisconnect()
        disconnects += 1
    }
    func stop() async { channel.continuation.finish() }
}

@MainActor
private final class ControlledSuggestions: SuggestionService {
    private let receiver = OSAllocatedUnfairLock<MeetingLinksHandler?>(initialState: nil)
    var linkReceiver: MeetingLinksHandler? { receiver.withLock { $0 } }
    var resumes = 0
    var recent: [Suggestion] { [] }
    nonisolated func stream() -> AsyncStream<Suggestion> { AsyncStream { $0.finish() } }
    nonisolated func simulate(_ suggestion: Suggestion) {}
    nonisolated func start(initialContext: String?, onMeetingLinks: @escaping MeetingLinksHandler) {
        receiver.withLock { $0 = onMeetingLinks }
    }
    func resume() async { resumes += 1 }
}

@MainActor
private final class ControlledCapture: ScreenshotCaptureService {
    var calls = 0
    var discards = 0
    var error: ScreenshotCaptureError?
    var beforeReturning: () async -> Void = {}
    func capture(for meetingID: Meeting.ID, triggerPhrase: String?) async throws -> MeetingScreenshot {
        calls += 1
        await beforeReturning()
        if let error { throw error }
        return MeetingScreenshot(capturedAt: .now, triggerPhrase: triggerPhrase, ocrText: "", imagePath: nil)
    }
    func discard(_ screenshot: MeetingScreenshot, for meetingID: Meeting.ID) async { discards += 1 }
}
