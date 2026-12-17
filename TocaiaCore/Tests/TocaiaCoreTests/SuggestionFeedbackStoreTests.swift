import Foundation
import Testing
@testable import TocaiaCore

@Suite("Suggestion feedback store")
struct SuggestionFeedbackStoreTests {

    @Test("accepted suggestions are persisted and returned newest first")
    func acceptedSuggestionsPersist() async throws {
        let store = try makeInMemoryMeetingStore()
        let meeting = try await store.startMeeting(title: "feedback", inputContext: nil)
        let first = Suggestion(
            id: UUID(),
            origin: .github,
            title: "PR 42",
            body: "Useful PR context.",
            badge: "PR #42",
            primaryURL: URL(string: "https://github.com/c3-oss/tocaia/pull/42"),
            reason: "Cited in meeting"
        )
        let second = Suggestion(
            id: UUID(),
            origin: .jira,
            title: "BUG-12",
            body: "Useful bug context."
        )

        try await store.recordAcceptedSuggestion(first, meetingID: meeting.id)
        try await store.recordAcceptedSuggestion(second, meetingID: meeting.id)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.map(\.suggestionID) == [second.id, first.id])
        #expect(digest.accepted.last?.primaryURL == first.primaryURL)
        #expect(digest.countsByOrigin[.github] == 1)
        #expect(digest.countsByOrigin[.jira] == 1)
    }

    @Test("recording the same suggestion twice updates instead of duplicating")
    func duplicateSuggestionUpdates() async throws {
        let store = try makeInMemoryMeetingStore()
        let suggestionID = UUID()
        let first = Suggestion(
            id: suggestionID,
            origin: .github,
            title: "Original",
            body: "Body"
        )
        let updated = Suggestion(
            id: suggestionID,
            origin: .github,
            title: "Updated",
            body: "Better body"
        )

        try await store.recordAcceptedSuggestion(first, meetingID: nil)
        try await store.recordAcceptedSuggestion(updated, meetingID: nil)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 1)
        #expect(digest.accepted.first?.title == "Updated")
        #expect(digest.countsByOrigin[.github] == 1)
    }

    @Test("deleting a meeting removes feedback tied to that meeting")
    func deleteMeetingRemovesFeedback() async throws {
        let store = try makeInMemoryMeetingStore()
        let meeting = try await store.startMeeting(title: "feedback", inputContext: nil)
        let tied = Suggestion(origin: .github, title: "Tied", body: "A")
        let global = Suggestion(origin: .jira, title: "Global", body: "B")

        try await store.recordAcceptedSuggestion(tied, meetingID: meeting.id)
        try await store.recordAcceptedSuggestion(global, meetingID: nil)
        try await store.deleteMeeting(id: meeting.id)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.map(\.suggestionID) == [global.id])
        #expect(digest.countsByOrigin[.github] == nil)
        #expect(digest.countsByOrigin[.jira] == 1)
    }

    @Test("stub re-accept updates content and moves the suggestion to newest")
    func stubReacceptUpdatesAndReorders() async throws {
        let store = StubSuggestionFeedbackStore()
        let suggestionID = UUID()
        let first = Suggestion(id: suggestionID, origin: .github, title: "Original", body: "Body")
        let other = Suggestion(origin: .jira, title: "Other", body: "B")
        let updated = Suggestion(id: suggestionID, origin: .github, title: "Updated", body: "Better body")

        try await store.recordAcceptedSuggestion(first, meetingID: nil)
        try await store.recordAcceptedSuggestion(other, meetingID: nil)
        try await store.recordAcceptedSuggestion(updated, meetingID: nil)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.map(\.suggestionID) == [suggestionID, other.id])
        #expect(digest.accepted.first?.title == "Updated")
        #expect(digest.countsByOrigin[.github] == 1)
        #expect(digest.countsByOrigin[.jira] == 1)
    }

    @Test("stub consolidation merges the same resource and sums acceptCount")
    func stubConsolidationMerges() async throws {
        let store = StubSuggestionFeedbackStore()
        let url = URL(string: "https://github.com/c3-oss/tocaia/pull/7")
        let old = Suggestion(id: UUID(), origin: .github, title: "PR 7 old", body: "a", primaryURL: url)
        let new = Suggestion(id: UUID(), origin: .github, title: "PR 7 new", body: "b", primaryURL: url)

        try await store.recordAcceptedSuggestion(old, meetingID: UUID())
        try await store.recordAcceptedSuggestion(new, meetingID: UUID())
        await store.consolidateAcceptedFeedback(maxRetained: 200)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 1)
        #expect(digest.accepted.first?.acceptCount == 2)
        #expect(digest.accepted.first?.title == "PR 7 new")
        #expect(digest.accepted.first?.meetingID == nil)
    }

    @Test("stub re-accept preserves an accumulated acceptCount")
    func stubReacceptPreservesCount() async throws {
        let store = StubSuggestionFeedbackStore()
        let url = URL(string: "https://example.com/keep")
        let a = Suggestion(id: UUID(), origin: .github, title: "A", body: "a", primaryURL: url)
        let b = Suggestion(id: UUID(), origin: .github, title: "B", body: "b", primaryURL: url)
        try await store.recordAcceptedSuggestion(a, meetingID: nil)
        try await store.recordAcceptedSuggestion(b, meetingID: nil)
        await store.consolidateAcceptedFeedback(maxRetained: 200)

        try await store.recordAcceptedSuggestion(b, meetingID: nil)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 1)
        #expect(digest.accepted.first?.acceptCount == 2)
    }
}
