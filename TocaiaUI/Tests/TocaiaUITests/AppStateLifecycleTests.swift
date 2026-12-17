import Foundation
import Testing
import TocaiaCore
@testable import TocaiaUI

@MainActor
@Suite("AppState meeting lifecycle")
struct AppStateLifecycleTests {
    @Test("stopMeeting stops audio before finalizing the meeting")
    func stopsAudioBeforeFinalize() async {
        let log = OrderLog()
        let app = AppState(
            audio: RecordingAudioCaptureService(log: log),
            transcript: StubTranscriptService(),
            suggestions: StubSuggestionService(),
            meetings: RecordingMeetingStore(log: log),
            telemetry: StubDebugTelemetryStore(),
            permissions: StubPermissionStore(),
            llm: .inMemory(rawKey: "chat"),
            summaryProvider: { _, _ in .init(contextBrief: "Complete", decisions: [], actionItems: []) }
        )

        await app.startMeeting(title: "ordering")
        await app.stopMeeting()

        let events = await log.events
        #expect(events == ["startMeeting", "audio.stop", "capture.ended", "finalize"])
    }

    @Test("concurrent startMeeting calls start exactly one meeting")
    func concurrentStartIsGuarded() async {
        let log = OrderLog()
        let app = AppState(
            audio: RecordingAudioCaptureService(log: log),
            transcript: StubTranscriptService(),
            suggestions: StubSuggestionService(),
            meetings: RecordingMeetingStore(log: log),
            telemetry: StubDebugTelemetryStore(),
            permissions: StubPermissionStore()
        )

        async let a: Void = app.startMeeting(title: "race")
        async let b: Void = app.startMeeting(title: "race")
        _ = await (a, b)

        let starts = await log.events.filter { $0 == "startMeeting" }.count
        #expect(starts == 1, "re-entry must not persist a second meeting; got \(starts)")
        #expect(app.activeMeeting != nil)
        await app.stopMeeting()
    }

    @Test("The chat setting at Stop controls summary work while writes drain", arguments: [false, true])
    func changeChatDuringStop(initiallyConfigured: Bool) async throws {
        let log = OrderLog()
        let store = RecordingMeetingStore(log: log)
        let app = AppState(
            audio: StubAudioCaptureService(),
            transcript: StubTranscriptService(),
            meetings: store,
            telemetry: StubDebugTelemetryStore(),
            permissions: StubPermissionStore(),
            summaryProvider: { _, _ in
                Issue.record("Changing chat availability during stop must not send the transcript")
                return nil
            }
        )
        if initiallyConfigured { try app.saveLLMConfig(.default, apiKey: "chat") }
        store.beforeCaptureEnd = { [weak app] in
            do {
                if initiallyConfigured { try app?.removeLLMKey() }
                else { try app?.saveLLMConfig(.default, apiKey: "chat") }
            } catch { Issue.record(error) }
        }
        await app.startMeeting(title: "Stop")
        await app.stopMeeting()
        #expect(store.summaryRequested == initiallyConfigured)
        #expect(await log.events.contains("summary.pending") == initiallyConfigured)
    }

    @Test("a healthy start is not flagged as degraded")
    func healthyStartIsNotDegraded() async {
        let log = OrderLog()
        let app = AppState(
            audio: RecordingAudioCaptureService(log: log),
            transcript: StubTranscriptService(),
            suggestions: StubSuggestionService(),
            meetings: RecordingMeetingStore(log: log),
            telemetry: StubDebugTelemetryStore(),
            permissions: StubPermissionStore()
        )
        await app.startMeeting(title: "healthy")
        #expect(app.captureDegraded == false)
        await app.stopMeeting()
        #expect(app.captureDegraded == false)
    }

    @Test("a failed audio start deletes the orphan meeting and surfaces an error")
    func failedStartLeavesNoOrphanAndSignals() async {
        let log = OrderLog()
        let app = AppState(
            audio: FailingAudioCaptureService(),
            transcript: StubTranscriptService(),
            suggestions: StubSuggestionService(),
            meetings: RecordingMeetingStore(log: log),
            telemetry: StubDebugTelemetryStore(),
            permissions: StubPermissionStore()
        )

        await app.startMeeting(title: "doomed")

        #expect(await log.events.contains("deleteMeeting"), "orphan meeting must be deleted")
        #expect(app.activeMeeting == nil)
        #expect(app.lastStartError != nil)
        #expect(app.captureState == .idle)
    }
}

actor OrderLog {
    private(set) var events: [String] = []
    func record(_ event: String) { events.append(event) }
}

final class RecordingAudioCaptureService: AudioCaptureService, @unchecked Sendable {
    private let log: OrderLog
    init(log: OrderLog) { self.log = log }
    var sources: [AudioSource] { get async { [] } }
    func levels() -> AsyncStream<AudioLevel> { AsyncStream { $0.finish() } }
    func start() async throws {}
    func stop() async { await log.record("audio.stop") }
}

@MainActor
final class RecordingMeetingStore: MeetingStore {
    var segments: [TranscriptSegment] = []
    var links: [(meetingID: Meeting.ID, mention: LinkMention)] = []
    var screenshots: [MeetingScreenshot] = []
    var beforeAppend: () async -> Void = {}
    var beforeCaptureEnd: () async -> Void = {}
    var summaryRequested: Bool?
    var failWrites = false
    private let log: OrderLog
    init(log: OrderLog) { self.log = log }
    func listMeetings() async -> [Meeting] { [] }
    func detail(for meetingID: Meeting.ID) async -> MeetingDetail? { nil }
    func startMeeting(title: String, inputContext: String?) async throws -> Meeting {
        await log.record("startMeeting")
        return Meeting(title: title, startedAt: Date(), duration: 0, inputContext: inputContext)
    }
    func appendSegment(_ segment: TranscriptSegment, to meetingID: Meeting.ID) async throws {
        await beforeAppend()
        if failWrites { throw MeetingStoreError.missingMeeting }
        segments.append(segment)
    }
    func markCaptureEnded(meetingID: Meeting.ID, at date: Date, summaryPending: Bool) async throws {
        summaryRequested = summaryPending
        await beforeCaptureEnd()
        await log.record("capture.ended")
    }
    func savePartialSummary(meetingID: Meeting.ID, contextBrief: String?) async throws {
        await log.record("summary.pending")
    }
    func finalize(
        meetingID: Meeting.ID,
        decisions: [Decision],
        actionItems: [ActionItem],
        contextBrief: String?
    ) async throws {
        await log.record("finalize")
    }
    func setActionItemDone(_ itemID: ActionItem.ID, done: Bool, in meetingID: Meeting.ID) async throws {}
    func renameMeeting(id: Meeting.ID, to title: String) async throws {}
    func deleteMeeting(id: Meeting.ID) async throws { await log.record("deleteMeeting") }
    func appendScreenshot(_ screenshot: MeetingScreenshot, to meetingID: Meeting.ID) async throws {
        if failWrites { throw MeetingStoreError.missingMeeting }
        screenshots.append(screenshot)
    }
    func appendLink(_ link: LinkMention, to meetingID: Meeting.ID) async throws {
        links.append((meetingID, link))
    }
}

struct AudioStartFailure: Error {}

final class FailingAudioCaptureService: AudioCaptureService, @unchecked Sendable {
    var sources: [AudioSource] { get async { [] } }
    func levels() -> AsyncStream<AudioLevel> { AsyncStream { $0.finish() } }
    func start() async throws { throw AudioStartFailure() }
    func stop() async {}
}
