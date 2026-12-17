import Foundation
import Testing
@testable import TocaiaCore

@Suite("SuggestionPrompts context cap")
struct SuggestionPromptsTests {
    @Test("a short context is included verbatim")
    func shortContextVerbatim() {
        let addendum = SuggestionPrompts.contextAddendum("Pricing review with Acme")
        #expect(addendum.contains("Pricing review with Acme"))
        #expect(!addendum.contains("[truncated]"))
    }

    @Test("an oversized context is bounded with a truncation marker")
    func oversizedContextIsCapped() {
        let huge = String(repeating: "x", count: 50_000)
        let addendum = SuggestionPrompts.contextAddendum(huge)
        #expect(addendum.contains("[truncated]"))
        // The pasted body is capped, so the whole addendum stays far below the
        // 50k input (cap + marker + a few lines of boilerplate).
        #expect(addendum.count <= SuggestionPrompts.inputContextCharCap + 200)
    }

    @Test("empty or whitespace context yields no addendum")
    func emptyContextNoAddendum() {
        #expect(SuggestionPrompts.contextAddendum(nil) == "")
        #expect(SuggestionPrompts.contextAddendum("   \n ") == "")
    }

    @Test("feedback addendum renders accepted examples")
    func feedbackAddendumRendersAcceptedExamples() {
        let digest = SuggestionPreferenceDigest(
            accepted: [
                SuggestionFeedback(
                    suggestionID: UUID(),
                    origin: .github,
                    title: "PR 42",
                    body: "This exact PR context helped in a previous meeting.",
                    reason: "asked for rollout"
                ),
            ],
            countsByOrigin: [.github: 1]
        )

        let addendum = SuggestionPrompts.feedbackAddendum(digest)
        #expect(addendum.contains("User feedback memory"))
        #expect(addendum.contains("Accepted origins: GitHub=1"))
        #expect(addendum.contains("PR 42"))
        #expect(addendum.contains("preference hints"))
    }

    @Test("feedback addendum is empty without feedback and capped when large")
    func feedbackAddendumEmptyAndCapped() {
        #expect(SuggestionPrompts.feedbackAddendum(nil) == "")
        #expect(SuggestionPrompts.feedbackAddendum(SuggestionPreferenceDigest()) == "")

        let huge = SuggestionFeedback(
            suggestionID: UUID(),
            origin: .document,
            title: String(repeating: "t", count: 5_000),
            body: String(repeating: "b", count: 10_000)
        )
        let addendum = SuggestionPrompts.feedbackAddendum(
            SuggestionPreferenceDigest(accepted: [huge], countsByOrigin: [.document: 1])
        )
        #expect(addendum.contains("[truncated]") || addendum.count < 2_700)
        #expect(addendum.count < 2_800)
    }

    @Test("feedback addendum marks reinforced suggestions")
    func feedbackAddendumMarksReinforcement() {
        let reinforced = SuggestionFeedback(
            suggestionID: UUID(),
            origin: .github,
            title: "PR 42",
            body: "Reinforced context.",
            acceptCount: 3
        )
        let single = SuggestionFeedback(
            suggestionID: UUID(),
            origin: .jira,
            title: "BUG 1",
            body: "Single context."
        )
        let addendum = SuggestionPrompts.feedbackAddendum(
            SuggestionPreferenceDigest(
                accepted: [reinforced, single],
                countsByOrigin: [.github: 1, .jira: 1]
            )
        )
        #expect(addendum.contains("×3"))
        #expect(addendum.contains("PR 42"))
        #expect(!addendum.contains("×1"))
    }
}
