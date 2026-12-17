import Foundation
import Testing
import TocaiaCore
@testable import TocaiaUI

@Suite("SuggestionCardView callback contract")
@MainActor
struct SuggestionCardViewTests {
    @Test("onHoverChange callback fires when invoked via the view init's stored closure")
    func onHoverChangeFires() {
        var hoverCalls: [Bool] = []
        var usefulCalls = 0
        var dismissCalls = 0
        let suggestion = Suggestion(
            origin: .markdown,
            title: "Test",
            body: "Body"
        )
        let view = SuggestionCardView(
            suggestion: suggestion,
            isStubMode: false,
            countdown: SuggestionCountdown(total: 15, remaining: 10, isPaused: false),
            onPrimary: {},
            onUseful: { usefulCalls += 1 },
            onDismiss: { dismissCalls += 1 },
            onHoverChange: { hoverCalls.append($0) }
        )
        view.onHoverChange(true)
        view.onHoverChange(false)
        view.onUseful()
        view.onDismiss()
        #expect(hoverCalls == [true, false])
        #expect(usefulCalls == 1)
        #expect(dismissCalls == 1)
    }

    @Test("SuggestionCountdown.progress is 0 at start and 1 at end")
    func countdownProgressBounds() {
        let start = SuggestionCountdown(total: 15, remaining: 15, isPaused: false)
        let end = SuggestionCountdown(total: 15, remaining: 0, isPaused: false)
        #expect(start.progress == 0)
        #expect(end.progress == 1)
    }
}
