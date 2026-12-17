import Foundation
import Testing
import TocaiaCore
@testable import TocaiaUI

@MainActor
@Suite("Meeting summary lifecycle")
struct AppStateSummaryTests {
    private let store = StubMeetingStore()
    private let provider = SummaryProbe()
    private let transcript = ReplayTranscriptService(turns: [
        .init(speakerName: "A", isSelf: true, text: "Ship Friday", delaySeconds: 0)
    ])

    private func start(withSpeech: Bool = true, withChat: Bool = true) async throws -> (AppState, Meeting.ID) {
        let app = AppState(
            audio: StubAudioCaptureService(),
            transcript: transcript,
            meetings: store,
            telemetry: StubDebugTelemetryStore(),
            permissions: StubPermissionStore(),
            summaryProvider: { [provider] segments, context in
                await provider.respond(to: segments, context: context)
            },
            isStubMode: false
        )
        try app.saveOpenAIKey("speech")
        if withChat { try app.saveLLMConfig(.default, apiKey: "chat") }
        await app.startMeeting(title: "Plan", inputContext: "Release")
        let id = try #require(app.activeMeeting?.id)
        if withSpeech { await transcript.play() }
        return (app, id)
    }

    private func detail(for id: Meeting.ID) async throws -> MeetingDetail {
        let detail = await store.detail(for: id)
        return try #require(detail)
    }

    @Test func partialThenFailedThenCompleteRetryUsesStoredTranscript() async throws {
        let (app, id) = try await start()
        provider.result = .init(
            contextBrief: "Partial",
            decisions: [Decision(text: "Incomplete")],
            actionItems: [ActionItem(text: "Incomplete")],
            isComplete: false
        )
        await app.stopMeeting()
        let partial = try await detail(for: id)
        #expect(partial.meeting.summaryPending)
        #expect(partial.meeting.contextBrief == "Partial")
        #expect(partial.decisions.isEmpty && partial.actionItems.isEmpty)

        provider.result = nil
        let failed = await app.retrySummary(for: id)
        #expect(!failed)
        let unchanged = try await detail(for: id)
        #expect(unchanged.meeting.summaryPending)
        #expect(unchanged.meeting.contextBrief == "Partial")
        #expect(!app.storageDegraded)

        provider.result = .init(
            contextBrief: "Complete",
            decisions: [Decision(text: "Ship")],
            actionItems: [ActionItem(text: "Publish")]
        )
        let succeeded = await app.retrySummary(for: id)
        #expect(succeeded)
        let complete = try await detail(for: id)
        #expect(!complete.meeting.summaryPending)
        #expect(complete.meeting.contextBrief == "Complete")
        #expect(complete.decisions.map(\.text) == ["Ship"])
        #expect(complete.actionItems.map(\.text) == ["Publish"])
        #expect(provider.segments == partial.transcript)
        #expect(provider.context == "Release")
        let redundant = await app.retrySummary(for: id)
        #expect(!redundant)
        #expect(provider.calls == 3)
    }

    @Test func emptyMeetingDoesNotOfferAnImpossibleRetry() async throws {
        let (app, id) = try await start(withSpeech: false)
        await app.stopMeeting()
        let saved = try await detail(for: id)
        #expect(!saved.meeting.summaryPending)
        #expect(provider.calls == 0)
    }

    @Test("Transcription alone completes without a pending summary", arguments: [false, true])
    func speechOnly(quit: Bool) async throws {
        let (app, id) = try await start(withChat: false)
        if quit { await app.shutdown() } else { await app.stopMeeting() }
        let saved = try await detail(for: id)
        #expect(saved.transcript.map(\.text) == ["Ship Friday"])
        #expect(!saved.meeting.summaryPending)
        #expect(saved.meeting.contextBrief == nil)
        #expect(provider.calls == 0)
        #expect(!app.storageDegraded)
    }

    @Test func removingChatBeforeStopLeavesOnlyTheTranscript() async throws {
        let (app, id) = try await start()
        try app.removeLLMKey()
        await app.stopMeeting()
        let saved = try await detail(for: id)
        #expect(!saved.meeting.summaryPending)
        #expect(provider.calls == 0)
    }

    @Test func removingChatAfterFailurePreservesThePendingBrief() async throws {
        let (app, id) = try await start()
        provider.result = .init(contextBrief: "Partial", decisions: [], actionItems: [], isComplete: false)
        await app.stopMeeting()
        try app.removeLLMKey()
        let retried = await app.retrySummary(for: id)
        #expect(!retried)
        let saved = try await detail(for: id)
        #expect(saved.meeting.summaryPending)
        #expect(saved.meeting.contextBrief == "Partial")
        #expect(provider.calls == 1)
    }

    @Test func quitSkipsSummaryAndKeepsFinalTranscriptForRetry() async throws {
        let (app, id) = try await start()
        await app.shutdown()
        let saved = try await detail(for: id)
        #expect(saved.meeting.summaryPending)
        #expect(saved.transcript.map(\.text) == ["Ship Friday"])
        #expect(provider.calls == 0)
    }

    @Test func quitCancelsSummaryAndDiscardsLateResponse() async throws {
        let (app, id) = try await start()
        provider.result = .init(contextBrief: "Late", decisions: [], actionItems: [])
        provider.delayReply = true
        let stop = Task { await app.stopMeeting() }
        try await eventually { provider.waiting != nil }
        let fallback = Task {
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            provider.release()
        }
        await app.shutdown()
        #expect(provider.waiting != nil)
        fallback.cancel()
        provider.release()
        await stop.value
        try await eventually { provider.cancelled }
        let saved = try await detail(for: id)
        #expect(saved.meeting.summaryPending)
        #expect(saved.meeting.contextBrief == nil)
        #expect(saved.transcript.map(\.text) == ["Ship Friday"])
    }

    @Test func retryExcludesCompetingRetryAndDeletion() async throws {
        let (app, id) = try await start()
        let active = await app.retrySummary(for: id)
        #expect(!active)
        await app.stopMeeting()
        provider.delayReply = true
        let retry = Task { await app.retrySummary(for: id) }
        try await eventually { provider.waiting != nil }
        #expect(app.retryingSummaryID == id)
        let competing = await app.retrySummary(for: id)
        #expect(!competing)
        await #expect(throws: MeetingStoreError.activeMeeting) { try await app.deleteMeeting(id: id) }
        provider.release()
        _ = await retry.value
        #expect(provider.calls == 2)
        #expect(app.retryingSummaryID == nil)
    }
}

@MainActor
private final class SummaryProbe {
    var result: MeetingSummarizer.Summary?
    var calls = 0
    var segments: [TranscriptSegment] = []
    var context: String?
    var delayReply = false
    var cancelled = false
    var waiting: CheckedContinuation<Void, Never>?

    func respond(to segments: [TranscriptSegment], context: String?) async -> MeetingSummarizer.Summary? {
        calls += 1
        self.segments = segments
        self.context = context
        if delayReply {
            await withCheckedContinuation { waiting = $0 }
        }
        cancelled = Task.isCancelled
        return result
    }

    func release() {
        waiting?.resume()
        waiting = nil
    }
}
