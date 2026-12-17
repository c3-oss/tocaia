import Foundation
import Testing
import TocaiaCore
@testable import TocaiaUI

@MainActor
@Suite("Meeting history and live session")
struct MeetingsViewModelTests {
    @Test("History reload and commands protect the active meeting until processing finishes")
    func activeMeetingProtection() async {
        let store = HistoryStore()
        let app = AppState(
            audio: StubAudioCaptureService(),
            transcript: StubTranscriptService(),
            meetings: store,
            telemetry: StubDebugTelemetryStore(),
            permissions: StubPermissionStore()
        )
        let model = MeetingsViewModel(store: store, activeMeetingID: { app.activeOrStartingMeetingID })
        await model.load()
        await app.startMeeting(title: store.second.title)
        await model.rename(meetingID: store.first.id, to: "Other meeting")
        #expect(model.filteredMeetings.map(\.id) == [store.first.id])
        await model.delete(meetingID: store.second.id)
        #expect(store.deleted.isEmpty)
        await app.stopMeeting()
        #expect(model.filteredMeetings.contains(store.second))
        await model.delete(meetingID: store.second.id)
        #expect(store.deleted == [store.second.id])
    }

    @Test("A late detail load cannot replace the current selection")
    func lateDetail() async throws {
        let store = HistoryStore()
        let model = MeetingsViewModel(store: store, activeMeetingID: { nil })
        store.blockFirst = true
        let first = Task { await model.select(.meeting(store.first.id)) }
        defer { store.releaseFirst() }
        try await waitUntil { store.pending != nil }
        await model.select(.meeting(store.second.id))
        store.releaseFirst()
        await first.value
        #expect(model.detail?.meeting.id == store.second.id)
    }

    @Test("Action changes refresh the shared detail and preserve it on failure")
    func updateSharedDetail() async {
        let store = HistoryStore()
        let model = MeetingsViewModel(store: store, activeMeetingID: { nil })
        await model.select(.meeting(store.first.id))
        await model.setActionItemDone(store.item.id, done: true, in: store.first.id)
        #expect(model.detail?.actionItems.first?.done == true)
        store.failWrites = true
        await model.setActionItemDone(store.item.id, done: false, in: store.first.id)
        #expect(model.changeFailed)
        #expect(model.detail?.actionItems.first?.done == true)
    }

    @Test("A summary retry refreshes partial and completed results in history and detail")
    func retrySummary() async {
        let store = HistoryStore(firstPending: true)
        let model = MeetingsViewModel(store: store, activeMeetingID: { nil })
        let meeting = store.first
        await model.select(.meeting(meeting.id))

        for completed in [false, true] {
            let brief = completed ? "Complete" : "Partial"
            await model.retrySummary(for: meeting.id) { id in
                store.first = Meeting(
                    id: id, title: meeting.title, startedAt: meeting.startedAt, duration: meeting.duration,
                    contextBrief: brief, summaryRecovery: completed ? nil : .retry
                )
                return completed
            }
            #expect(model.summaryRetryFailed == !completed)
            #expect(model.meetings.first?.summaryPending == !completed)
            #expect(model.detail?.meeting.contextBrief == brief)
        }
        await model.retrySummary(for: meeting.id) { _ in
            Issue.record("A completed summary must not run again")
            return false
        }
    }

    @Test("An interrupted transcript offers optional generation and preserves a failed request after reselecting")
    func recoveredTranscript() async {
        let store = HistoryStore()
        let id = store.first.id
        store.first = Meeting(
            id: id, title: "Recovered", startedAt: .now, duration: 9,
            summaryRecovery: .generate, captureInterrupted: true
        )
        let model = MeetingsViewModel(store: store, activeMeetingID: { nil })
        await model.select(.meeting(id))
        #expect(!model.showsSummaryRecovery(chatConfigured: false))
        #expect(model.showsSummaryRecovery(chatConfigured: true))
        await model.retrySummary(for: id) { _ in
            store.first = Meeting(
                id: id, title: "Recovered", startedAt: store.first.startedAt, duration: 9,
                summaryRecovery: .retry, captureInterrupted: true
            )
            return false
        }
        await model.select(.now)
        await model.select(.meeting(id))
        #expect(!model.summaryRetryFailed)
        #expect(model.showsSummaryRecovery(chatConfigured: false))
        #expect(model.showsSummaryRecovery(chatConfigured: true))
    }

    @Test("An interrupted meeting with only interim speech has no retry action")
    func missingSummaryInput() async {
        let store = HistoryStore(firstPending: true)
        store.transcript = [
            .init(timestamp: .now, speaker: .me, text: "Pending", isFinal: false),
            .init(timestamp: .now, speaker: .me, text: "  ")
        ]
        let model = MeetingsViewModel(store: store, activeMeetingID: { nil })
        await model.select(.meeting(store.first.id))
        #expect(!model.hasSummaryInput)
        #expect(!model.canRetrySummary(for: store.first.id))
    }

    @Test("A failed retry never attaches its warning to another meeting")
    func retryAfterSelectionChange() async {
        let store = HistoryStore(firstPending: true)
        let model = MeetingsViewModel(store: store, activeMeetingID: { nil })
        await model.select(.meeting(store.first.id))
        await model.retrySummary(for: store.first.id) { _ in
            await model.select(.meeting(store.second.id))
            return false
        }
        #expect(model.detail?.meeting.id == store.second.id)
        #expect(!model.summaryRetryFailed)
    }

    @Test("An in-flight retry protects its meeting against deletion and duplicate requests")
    func protectSummaryInProgress() async {
        let store = HistoryStore(firstPending: true)
        let model = MeetingsViewModel(store: store, activeMeetingID: { nil }, retryingSummaryID: { store.first.id })
        await model.select(.meeting(store.first.id))
        await model.retrySummary(for: store.first.id) { _ in
            Issue.record("A retry is already in progress")
            return false
        }
        await model.delete(meetingID: store.first.id)
        #expect(store.deleted.isEmpty)
        #expect(model.canDelete(store.second.id))
    }

    @Test("A live view resets its transcript and rejects late events from the previous meeting")
    func sessionIsolation() async throws {
        let model = LiveSessionViewModel()
        let audio = StubAudioCaptureService()
        let telemetry = StubDebugTelemetryStore()
        let first = HistoryTranscript(text: "First")
        model.start(audio: audio, transcript: first, telemetry: telemetry)
        defer { model.stop() }
        try await waitUntil { model.segments.first?.text == "First" }
        let second = HistoryTranscript(text: "Second")
        model.start(audio: audio, transcript: second, telemetry: telemetry)
        #expect(model.segments.isEmpty)
        first.channel.continuation.yield(.init(timestamp: .now, speaker: .me, text: "Late"))
        try await waitUntil { model.segments.first?.text == "Second" }
        #expect(model.segments.count == 1)
        model.stop()
        #expect(model.segments.isEmpty)
    }

    private func waitUntil(_ ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !ready(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(ready())
    }
}

private final class HistoryTranscript: TranscriptService {
    let channel = AsyncStream<TranscriptSegment>.makeStream()
    let backlog: [TranscriptSegment]

    init(text: String) {
        backlog = [.init(timestamp: .now, speaker: .me, text: text)]
    }

    func stream() -> AsyncStream<TranscriptSegment> { channel.stream }
}

@MainActor
private final class HistoryStore: MeetingStore {
    var first: Meeting
    var transcript = [TranscriptSegment(timestamp: .now, speaker: .me, text: "Review")]
    let second = Meeting(title: "B", startedAt: .now, duration: 1)
    var item = ActionItem(text: "Review")
    var failWrites = false
    var deleted: [Meeting.ID] = []
    var blockFirst = false
    var pending: CheckedContinuation<Void, Never>?

    init(firstPending: Bool = false) {
        first = Meeting(title: "A", startedAt: .now, duration: 1, summaryRecovery: firstPending ? .retry : nil)
    }

    func listMeetings() async -> [Meeting] { [first, second].filter { !deleted.contains($0.id) } }

    func detail(for meetingID: Meeting.ID) async -> MeetingDetail? {
        if meetingID == first.id {
            if blockFirst { await withCheckedContinuation { pending = $0 } }
            return MeetingDetail(meeting: first, actionItems: [item], transcript: transcript)
        }
        return MeetingDetail(meeting: second)
    }

    func releaseFirst() {
        pending?.resume()
        pending = nil
    }

    func setActionItemDone(_ itemID: ActionItem.ID, done: Bool, in meetingID: Meeting.ID) async throws {
        guard !failWrites else { throw MeetingStoreError.missingMeeting }
        item.done = done
    }

    func deleteMeeting(id: Meeting.ID) async throws { deleted.append(id) }
    func startMeeting(title: String, inputContext: String?) async throws -> Meeting { second }
    func appendSegment(_ segment: TranscriptSegment, to meetingID: Meeting.ID) async throws {}
    func markCaptureEnded(meetingID: Meeting.ID, at date: Date, summaryPending: Bool) async throws {}
    func savePartialSummary(meetingID: Meeting.ID, contextBrief: String?) async throws {}
    func finalize(
        meetingID: Meeting.ID,
        decisions: [Decision],
        actionItems: [ActionItem],
        contextBrief: String?
    ) async throws {}
    func renameMeeting(id: Meeting.ID, to title: String) async throws {}
    func appendScreenshot(_ screenshot: MeetingScreenshot, to meetingID: Meeting.ID) async throws {}
    func appendLink(_ link: LinkMention, to meetingID: Meeting.ID) async throws {}
}
