import Foundation
import Testing
@testable import TocaiaCore

@Suite("SwiftDataMeetingStore finalize idempotency")
struct MeetingStoreFinalizeTests {

    @Test("finalizing twice does not duplicate decisions or action items")
    func doubleFinalizeIsIdempotent() async throws {
        let store = try makeInMemoryMeetingStore()
        let meeting = try await store.startMeeting(title: "x", inputContext: nil)

        let decisions = [Decision(text: "ship it")]
        let items = [ActionItem(assignee: "Ana", text: "write docs", dueDate: nil)]
        try await store.finalize(meetingID: meeting.id, decisions: decisions, actionItems: items, contextBrief: "brief")
        // A re-entrant second finalize (double stop) must be a no-op.
        try await store.finalize(meetingID: meeting.id, decisions: decisions, actionItems: items, contextBrief: "brief 2")

        let detail = await store.detail(for: meeting.id)
        #expect(detail?.decisions.count == 1)
        #expect(detail?.actionItems.count == 1)
        #expect(detail?.meeting.contextBrief == "brief")
    }
}
