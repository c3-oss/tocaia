import Foundation
import SwiftData
import Testing
@testable import TocaiaCore

@Suite("Suggestion feedback consolidation")
struct SuggestionFeedbackConsolidationTests {

    private func suggestion(_ title: String, url: String?, origin: SuggestionOrigin = .github) -> Suggestion {
        Suggestion(
            id: UUID(),
            origin: origin,
            title: title,
            body: "body for \(title)",
            primaryURL: url.flatMap(URL.init(string:))
        )
    }

    @Test("merges repeated accepts of the same resource and sums acceptCount")
    func mergesSameResource() async throws {
        let store = try makeInMemoryMeetingStore()
        let m1 = try await store.startMeeting(title: "a", inputContext: nil)
        let m2 = try await store.startMeeting(title: "b", inputContext: nil)
        let url = "https://github.com/c3-oss/tocaia/pull/42"

        try await store.recordAcceptedSuggestion(suggestion("PR 42 (old)", url: url), meetingID: m1.id)
        try await Task.sleep(for: .milliseconds(5))
        try await store.recordAcceptedSuggestion(suggestion("PR 42 (new)", url: url), meetingID: m2.id)

        await store.consolidateAcceptedFeedback(maxRetained: 200)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 1)
        #expect(digest.accepted.first?.acceptCount == 2)
        #expect(digest.accepted.first?.title == "PR 42 (new)")
        #expect(digest.accepted.first?.meetingID == nil)
        #expect(digest.countsByOrigin[.github] == 1)

        try await store.deleteMeeting(id: m2.id)
        let surviving = await store.acceptedSuggestionDigest(limit: 8)
        #expect(surviving.accepted.first?.acceptCount == 1)
        #expect(surviving.accepted.first?.title == "PR 42 (old)")
        #expect(surviving.accepted.first?.meetingID == m1.id)
        #expect(!SuggestionPrompts.feedbackAddendum(surviving).contains("PR 42 (new)"))
        try await store.deleteMeeting(id: m1.id)
        #expect(await store.acceptedSuggestionDigest(limit: 8).isEmpty)
    }

    @Test("matching LLM titles stay scoped to their meeting", arguments: [false, true])
    func matchingTitles(reuseSuggestionID: Bool) async throws {
        let store = try makeInMemoryMeetingStore()
        let first = try await store.startMeeting(title: "A", inputContext: nil)
        let second = try await store.startMeeting(title: "B", inputContext: nil)
        let a = Suggestion(origin: .llm, title: "Next steps", body: "For A")
        let b = Suggestion(
            id: reuseSuggestionID ? a.id : UUID(),
            origin: .llm,
            title: " NEXT  STEPS ",
            body: "Private body",
            reason: "Private reason"
        )
        for feedback in [store, StubSuggestionFeedbackStore()] as [any SuggestionFeedbackStore] {
            try await feedback.recordAcceptedSuggestion(a, meetingID: first.id)
            try await feedback.recordAcceptedSuggestion(b, meetingID: second.id)
            await feedback.consolidateAcceptedFeedback(maxRetained: 200)
            let digest = await feedback.acceptedSuggestionDigest(limit: 8)
            #expect(digest.accepted.count == 2)
            #expect(digest.countsByOrigin[.llm] == 2)
        }

        try await store.deleteMeeting(id: second.id)
        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.map(\.meetingID) == [first.id])
        #expect(digest.accepted.first?.body == "For A")
        #expect(digest.accepted.first?.acceptCount == 1)
        #expect(!SuggestionPrompts.feedbackAddendum(digest).contains("Private"))
    }

    @Test("URL paths and query values remain case-sensitive")
    func exactResourceURLs() async throws {
        let store = try makeInMemoryMeetingStore()
        let meeting = try await store.startMeeting(title: "A", inputContext: nil)
        for path in ["Doc?ref=a", "doc?ref=a", "doc?ref=A"] {
            let item = suggestion("Doc", url: "https://example.com/\(path)")
            try await store.recordAcceptedSuggestion(item, meetingID: meeting.id)
        }
        await store.consolidateAcceptedFeedback(maxRetained: 200)
        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 3)
    }

    @Test("legacy aggregates stay out of prompts and are purged on maintenance", arguments: [false, true])
    func legacyAggregates(deleteMeeting: Bool) async throws {
        let schema = PersistenceContainer.schema
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        let context = ModelContext(container)
        let legacy = Suggestion(origin: .llm, title: "Review", body: "Private")
        context.insert(SuggestionFeedbackRecord(SuggestionFeedback(suggestion: legacy, acceptCount: 2)))
        try context.save()
        let store = SwiftDataMeetingStore(modelContainer: container)
        #expect(await store.acceptedSuggestionDigest(limit: 8).isEmpty)
        let current = Suggestion(id: legacy.id, origin: .llm, title: "Review", body: "Current")
        try await store.recordAcceptedSuggestion(current, meetingID: nil)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<SuggestionFeedbackRecord>()) == 2)
        if deleteMeeting {
            let meeting = try await store.startMeeting(title: "Cleanup", inputContext: nil)
            try await store.deleteMeeting(id: meeting.id)
        } else {
            await store.consolidateAcceptedFeedback(maxRetained: 1)
        }
        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.map(\.body) == ["Current"])
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<SuggestionFeedbackRecord>()) == 1)
    }

    @Test("does not merge different resources")
    func keepsDistinctResources() async throws {
        let store = try makeInMemoryMeetingStore()
        try await store.recordAcceptedSuggestion(suggestion("PR 1", url: "https://example.com/1"), meetingID: nil)
        try await store.recordAcceptedSuggestion(suggestion("PR 2", url: "https://example.com/2"), meetingID: nil)
        try await store.recordAcceptedSuggestion(suggestion("Doc", url: nil, origin: .jira), meetingID: nil)

        await store.consolidateAcceptedFeedback(maxRetained: 200)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 3)
        #expect(digest.accepted.allSatisfy { $0.acceptCount == 1 })
    }

    @Test("retention cap keeps the most reinforced over a fresher single accept")
    func capKeepsReinforced() async throws {
        let store = try makeInMemoryMeetingStore()
        let meeting = try await store.startMeeting(title: "Reinforced", inputContext: nil)
        let url = "https://example.com/reinforced"
        try await store.recordAcceptedSuggestion(suggestion("R1", url: url), meetingID: meeting.id)
        try await store.recordAcceptedSuggestion(suggestion("R2", url: url), meetingID: meeting.id)
        await store.consolidateAcceptedFeedback(maxRetained: 200)

        try await store.recordAcceptedSuggestion(suggestion("Fresh", url: "https://example.com/fresh"), meetingID: nil)

        await store.consolidateAcceptedFeedback(maxRetained: 1)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 1)
        #expect(digest.accepted.first?.acceptCount == 2)
        #expect(digest.accepted.first?.primaryURL?.absoluteString == url)
    }

    @Test("fresh feedback defaults to acceptCount 1 and consolidation is a no-op under cap")
    func freshDefaultsToOne() async throws {
        let store = try makeInMemoryMeetingStore()
        try await store.recordAcceptedSuggestion(suggestion("Solo", url: "https://example.com/solo"), meetingID: nil)

        await store.consolidateAcceptedFeedback(maxRetained: 200)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 1)
        #expect(digest.accepted.first?.acceptCount == 1)
    }

    @Test("consolidation is idempotent")
    func consolidationIsIdempotent() async throws {
        let store = try makeInMemoryMeetingStore()
        let url = "https://example.com/idem"
        try await store.recordAcceptedSuggestion(suggestion("I1", url: url), meetingID: nil)
        try await store.recordAcceptedSuggestion(suggestion("I2", url: url), meetingID: nil)

        await store.consolidateAcceptedFeedback(maxRetained: 200)
        await store.consolidateAcceptedFeedback(maxRetained: 200)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 1)
        #expect(digest.accepted.first?.acceptCount == 2)
    }

    @Test("records with neither a URL nor a title are not merged together")
    func keepsUnkeyableRecordsSeparate() async throws {
        let store = try makeInMemoryMeetingStore()
        try await store.recordAcceptedSuggestion(
            Suggestion(id: UUID(), origin: .document, title: "", body: "a"),
            meetingID: nil
        )
        try await store.recordAcceptedSuggestion(
            Suggestion(id: UUID(), origin: .document, title: "", body: "b"),
            meetingID: nil
        )

        await store.consolidateAcceptedFeedback(maxRetained: 200)

        let digest = await store.acceptedSuggestionDigest(limit: 8)
        #expect(digest.accepted.count == 2)
    }
}
