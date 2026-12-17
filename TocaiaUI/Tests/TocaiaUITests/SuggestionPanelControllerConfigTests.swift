import AppKit
import Testing
import TocaiaCore
@testable import TocaiaUI

@Suite("Suggestion panel")
@MainActor
struct SuggestionPanelControllerConfigTests {
    @Test("Controller follows its injected UI settings")
    func followsUISettings() async throws {
        let store = ConfigFileStore.inMemory()
        let controller = SuggestionPanelController(configStore: store)
        defer { controller.detach() }
        #expect(controller.model.defaultDuration == 15)
        #expect(controller.model.maxVisible == 4)
        try store.update {
            $0.ui.suggestionAutoDismissSeconds = 20
            $0.ui.suggestionMaxVisible = 2
            $0.ui.suggestionCardCorner = "top_leading"
        }
        for _ in 0..<100 {
            if controller.model.maxVisible == 2 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(controller.model.defaultDuration == 20)
        #expect(controller.model.maxVisible == 2)
        #expect(controller.corner == .topLeading)
    }

    @Test("Mixed-height cards have a fixed gap and stay inside the display", arguments: SuggestionCorner.allCases)
    func mixedHeights(_ corner: SuggestionCorner) throws {
        let frame = NSRect(x: -1_100, y: 90, width: 1_100, height: 750)
        let sizes = [300, 140, 290, 185].map { NSSize(width: 360, height: CGFloat($0)) }
        let origins = corner.stackOrigins(in: frame, sizes: sizes)
        try #require(origins.count == 3)
        let cards = zip(origins, sizes.suffix(origins.count)).map { NSRect(origin: $0.0, size: $0.1) }
        for card in cards {
            #expect(frame.insetBy(dx: 24, dy: 24).contains(card))
        }
        for (first, second) in zip(cards, cards.dropFirst()) {
            let gap = max(first.minY, second.minY) - min(first.maxY, second.maxY)
            #expect(gap == 8)
        }
    }
}
