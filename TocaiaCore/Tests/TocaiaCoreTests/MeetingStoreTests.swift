import Foundation
import SwiftData
import Testing
@testable import TocaiaCore

func makeInMemoryMeetingStore() throws -> SwiftDataMeetingStore {
    let schema = PersistenceContainer.schema
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    return try SwiftDataMeetingStore(modelContainer: ModelContainer(for: schema, configurations: config))
}

@Suite("Meeting storage boundaries")
struct MeetingStoreTests {
    @Test("Meetings decode historical snapshots and round-trip pending summaries")
    func meetingCodable() throws {
        let source = Meeting(
            title: "Snapshot",
            startedAt: Date(timeIntervalSinceReferenceDate: 12),
            duration: 17,
            contextBrief: "Partial",
            summaryRecovery: .retry,
            captureInterrupted: true
        )
        let encoded = try JSONEncoder().encode(source)
        #expect(try JSONDecoder().decode(Meeting.self, from: encoded) == source)
        var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "summaryRecovery")
        legacy["summaryPending"] = true
        let pending = try JSONSerialization.data(withJSONObject: legacy)
        #expect(try JSONDecoder().decode(Meeting.self, from: pending) == source)
        legacy.removeValue(forKey: "summaryPending")
        legacy.removeValue(forKey: "captureInterrupted")
        let data = try JSONSerialization.data(withJSONObject: legacy)
        let decoded = try JSONDecoder().decode(Meeting.self, from: data)
        #expect(!decoded.summaryPending)
        #expect(!decoded.captureInterrupted)
        #expect(decoded.contextBrief == source.contextBrief)
    }

    @Test("Ending capture without a summary closes the meeting in a single write")
    func closeWithoutSummary() async throws {
        let stores: [any MeetingStore] = [try makeInMemoryMeetingStore(), StubMeetingStore()]
        for store in stores {
            let meeting = try await store.startMeeting(title: "Local", inputContext: nil)
            let end = meeting.startedAt.addingTimeInterval(10)
            try await store.markCaptureEnded(meetingID: meeting.id, at: end, summaryPending: false)
            let closed = await store.listMeetings().first
            #expect(closed?.summaryPending == false)
            #expect(closed?.captureInterrupted == false)
            #expect(closed?.duration == 10)
            try await store.markCaptureEnded(meetingID: meeting.id, at: end.addingTimeInterval(2))
            try await store.savePartialSummary(meetingID: meeting.id, contextBrief: "Unexpected")
            try await store.finalize(
                meetingID: meeting.id,
                decisions: [],
                actionItems: [ActionItem(text: "Unexpected")],
                contextBrief: "Unexpected"
            )
            let detail = await store.detail(for: meeting.id)
            #expect(detail?.meeting == closed)
            #expect(detail?.actionItems.isEmpty == true)
        }
    }

    @Test("A partial summary stays retryable until the first successful completion")
    func partialSummary() async throws {
        let stores: [any MeetingStore] = [try makeInMemoryMeetingStore(), StubMeetingStore()]
        for store in stores {
            let meeting = try await store.startMeeting(title: "Interrupted", inputContext: "Agenda")
            #expect(!meeting.summaryPending)
            let segment = TranscriptSegment(timestamp: .now, speaker: .me, text: "Start")
            try await store.appendSegment(segment, to: meeting.id)
            try await store.markCaptureEnded(meetingID: meeting.id, at: meeting.startedAt.addingTimeInterval(11))
            #expect(await store.listMeetings().first?.summaryPending == true)
            try await store.savePartialSummary(meetingID: meeting.id, contextBrief: "Partial")
            try await store.savePartialSummary(meetingID: meeting.id, contextBrief: nil)
            let pending = await store.detail(for: meeting.id)
            #expect(pending?.meeting.summaryPending == true)
            #expect(pending?.meeting.contextBrief == "Partial")
            #expect(pending?.transcript == [segment])
            #expect(pending?.actionItems.isEmpty == true)
            #expect(pending?.decisions.isEmpty == true)

            let decision = Decision(text: "Ship")
            let action = ActionItem(text: "Review")
            try await store.finalize(
                meetingID: meeting.id,
                decisions: [decision],
                actionItems: [action],
                contextBrief: "Complete"
            )
            try await store.savePartialSummary(meetingID: meeting.id, contextBrief: "Stale")
            try await store.finalize(
                meetingID: meeting.id,
                decisions: [Decision(text: "Stale")],
                actionItems: [ActionItem(text: "Stale")],
                contextBrief: "Stale"
            )
            let complete = await store.detail(for: meeting.id)
            #expect(await store.listMeetings().first?.summaryPending == false)
            #expect(complete?.meeting.summaryPending == false)
            #expect(complete?.meeting.contextBrief == "Complete")
            #expect(complete?.meeting.duration == 11)
            #expect(complete?.decisions == [decision])
            #expect(complete?.actionItems == [action])
        }
    }

    @Test("The end of capture fixes the duration before summary finalization")
    func endBeforeSummary() async throws {
        let store = try makeInMemoryMeetingStore()
        let meeting = try await store.startMeeting(title: "Session", inputContext: nil)
        #expect(await store.listMeetings().isEmpty)
        let end = meeting.startedAt.addingTimeInterval(10)
        try await store.markCaptureEnded(meetingID: meeting.id, at: end)
        try await store.markCaptureEnded(meetingID: meeting.id, at: end.addingTimeInterval(60))
        #expect(await store.listMeetings().first?.duration == 10)
        try await store.finalize(meetingID: meeting.id, decisions: [], actionItems: [], contextBrief: "First")
        try await store.finalize(meetingID: meeting.id, decisions: [], actionItems: [], contextBrief: "Second")
        let detail = await store.detail(for: meeting.id)
        #expect(detail?.meeting.duration == 10)
        #expect(detail?.meeting.contextBrief == "First")
    }

    @Test("Action items and transcript segments belong to one meeting")
    func ownerChecks() async throws {
        let store = try makeInMemoryMeetingStore()
        let first = try await store.startMeeting(title: "First", inputContext: nil)
        let second = try await store.startMeeting(title: "Second", inputContext: nil)
        let segment = TranscriptSegment(timestamp: .now, speaker: .me, text: "Complete")
        let partial = TranscriptSegment(id: segment.id, timestamp: .now, speaker: .me, text: "Comp", isFinal: false)
        try await store.appendSegment(segment, to: first.id)
        try await store.appendSegment(partial, to: first.id)
        await #expect(throws: MeetingStoreError.invalidOwner) {
            try await store.appendSegment(partial, to: second.id)
        }
        let item = ActionItem(text: "Review")
        try await store.finalize(meetingID: first.id, decisions: [], actionItems: [item], contextBrief: nil)
        await #expect(throws: MeetingStoreError.invalidOwner) {
            try await store.setActionItemDone(item.id, done: true, in: second.id)
        }
        let detail = await store.detail(for: first.id)
        #expect(detail?.actionItems.first?.done == false)
        #expect(detail?.transcript.first?.text == "Complete")
        #expect(detail?.transcript.first?.isFinal == true)
        try await store.setActionItemDone(item.id, done: true, in: first.id)
        #expect(await store.detail(for: first.id)?.actionItems.first?.done == true)
    }

    @Test("Stub history keeps finished sessions and reflects renames and deletions")
    func stubMeetingHistory() async throws {
        let store = StubMeetingStore()
        let initial = await store.listMeetings()
        let meeting = try await store.startMeeting(title: "Demo", inputContext: "Agenda")
        #expect(await store.listMeetings() == initial)
        let partial = TranscriptSegment(timestamp: .now, speaker: .me, text: "Fin", isFinal: false)
        let final = TranscriptSegment(id: partial.id, timestamp: .now, speaker: .me, text: "Final")
        try await store.appendSegment(partial, to: meeting.id)
        try await store.appendSegment(final, to: meeting.id)
        let link = LinkMention(origin: .github, title: "Reference", subtitle: "")
        try await store.appendLink(link, to: meeting.id)
        let shot = MeetingScreenshot(capturedAt: .now, triggerPhrase: nil, ocrText: "Screen", imagePath: nil)
        try await store.appendScreenshot(shot, to: meeting.id)
        try await store.markCaptureEnded(meetingID: meeting.id, at: meeting.startedAt.addingTimeInterval(17))
        #expect(await store.listMeetings().first?.id == meeting.id)

        let decision = Decision(text: "Ship")
        let item = ActionItem(text: "Review")
        try await store.finalize(meetingID: meeting.id, decisions: [decision], actionItems: [item], contextBrief: "Brief")
        try await store.finalize(meetingID: meeting.id, decisions: [], actionItems: [], contextBrief: nil)
        try await store.renameMeeting(id: meeting.id, to: "  Renamed  ")
        let history = await store.listMeetings()
        #expect(history.count == initial.count + 1)
        #expect(history.first?.title == "Renamed")
        let detail = await store.detail(for: meeting.id)
        #expect(detail?.meeting == history.first)
        #expect(detail?.meeting.duration == 17)
        #expect(detail?.meeting.contextBrief == "Brief")
        #expect(detail?.meeting.inputContext == "Agenda")
        #expect(detail?.transcript == [final])
        #expect(detail?.links == [link])
        #expect(detail?.screenshots == [shot])
        #expect(detail?.decisions == [decision])
        #expect(detail?.actionItems == [item])

        try await store.deleteMeeting(id: meeting.id)
        #expect(await store.listMeetings() == initial)
        #expect(await store.detail(for: meeting.id) == nil)
    }

    @Test("The stub preserves action item changes for the matching meeting")
    func stubActionItems() async throws {
        let store = StubMeetingStore()
        let meetings = await store.listMeetings()
        let first = try #require(meetings.first)
        let detail = await store.detail(for: first.id)
        let item = try #require(detail?.actionItems.first)
        try await store.setActionItemDone(item.id, done: !item.done, in: first.id)
        #expect(await store.detail(for: first.id)?.actionItems.first?.done == !item.done)
        #expect(await store.detail(for: UUID()) == nil)
    }

    @Test("Late writes to a deleted meeting fail explicitly")
    func deletedOwner() async throws {
        let store = try makeInMemoryMeetingStore()
        let meeting = try await store.startMeeting(title: "First", inputContext: nil)
        try await store.deleteMeeting(id: meeting.id)
        let segment = TranscriptSegment(timestamp: .now, speaker: .me, text: "Late")
        let image = MeetingScreenshot(capturedAt: .now, triggerPhrase: nil, ocrText: "Late", imagePath: nil)
        let link = LinkMention(origin: .github, title: "Late", subtitle: "")
        await #expect(throws: MeetingStoreError.missingMeeting) {
            try await store.appendSegment(segment, to: meeting.id)
        }
        await #expect(throws: MeetingStoreError.missingMeeting) {
            try await store.appendScreenshot(image, to: meeting.id)
        }
        await #expect(throws: MeetingStoreError.missingMeeting) {
            try await store.appendLink(link, to: meeting.id)
        }
        await #expect(throws: MeetingStoreError.missingMeeting) {
            try await store.savePartialSummary(meetingID: meeting.id, contextBrief: "Late")
        }
        await #expect(throws: MeetingStoreError.missingMeeting) {
            try await store.finalize(meetingID: meeting.id, decisions: [], actionItems: [], contextBrief: nil)
        }
        await #expect(throws: MeetingStoreError.missingMeeting) {
            let suggestion = Suggestion(origin: .llm, title: "Late", body: "Rejected")
            try await store.recordAcceptedSuggestion(suggestion, meetingID: meeting.id)
        }
    }

    @Test("Repeated suggestions from one meeting stay scoped to it")
    func retainedOwner() async throws {
        let store = try makeInMemoryMeetingStore()
        let meeting = try await store.startMeeting(title: "Session", inputContext: nil)
        let stores: [any SuggestionFeedbackStore] = [store, StubSuggestionFeedbackStore()]
        for feedback in stores {
            for _ in 0..<2 {
                let suggestion = Suggestion(origin: .llm, title: "Reference", body: "Context")
                try await feedback.recordAcceptedSuggestion(suggestion, meetingID: meeting.id)
            }
            await feedback.consolidateAcceptedFeedback(maxRetained: 200)
            let digest = await feedback.acceptedSuggestionDigest(limit: 8)
            #expect(digest.accepted.first?.meetingID == meeting.id)
            #expect(digest.accepted.first?.acceptCount == 2)
        }
        try await store.deleteMeeting(id: meeting.id)
        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.isEmpty)
        #expect(digest.countsByOrigin.isEmpty)
    }
}
