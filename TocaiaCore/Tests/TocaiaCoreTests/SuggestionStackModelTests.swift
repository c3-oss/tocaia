import Foundation
import Testing
@testable import TocaiaCore

@Suite("SuggestionStackModel")
@MainActor
struct SuggestionStackModelTests {
    private func makeSuggestion(_ title: String) -> Suggestion {
        Suggestion(
            origin: .llm,
            title: title,
            body: "body of \(title)",
            badge: nil,
            primaryURL: nil,
            timestamp: .now,
            reason: nil
        )
    }

    @Test("Push respects maxVisible and drops the oldest slot")
    func pushTrimsToMax() {
        let model = SuggestionStackModel()
        model.maxVisible = 4
        for index in 0..<6 {
            model.push(makeSuggestion("s\(index)"))
        }
        #expect(model.slots.count == 4)
        #expect(model.slots.first?.suggestion.title == "s2")
        #expect(model.top?.suggestion.title == "s5")
    }

    @Test("Tick decrements remaining and expires slots when their countdown hits zero")
    func tickExpiresSlots() {
        let model = SuggestionStackModel()
        model.defaultDuration = 1
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let slot = model.push(makeSuggestion("once"), now: t0)
        #expect(model.slots.count == 1)
        model.tick(now: t0.addingTimeInterval(0.4))
        #expect(model.slots.first?.remaining ?? 0 > 0.5)
        model.tick(now: t0.addingTimeInterval(1.2))
        #expect(model.slots.isEmpty)
        #expect(slot.totalDuration == 1)
    }

    @Test("Pause freezes the countdown and resume continues from the remaining time")
    func pauseResumeFreezesCountdown() {
        let model = SuggestionStackModel()
        model.defaultDuration = 10
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let slot = model.push(makeSuggestion("hover"), now: t0)
        model.tick(now: t0.addingTimeInterval(2))
        model.pause(id: slot.id)
        model.tick(now: t0.addingTimeInterval(7))
        let pausedRemaining = model.slots.first?.remaining ?? 0
        #expect(pausedRemaining > 7.5 && pausedRemaining < 8.5)
        model.resume(id: slot.id)
        model.tick(now: t0.addingTimeInterval(8))
        let postResumeRemaining = model.slots.first?.remaining ?? 0
        #expect(postResumeRemaining > 6.5 && postResumeRemaining < 7.5)
    }

    @Test("Dismiss removes only the specified slot")
    func dismissRemovesSpecificSlot() {
        let model = SuggestionStackModel()
        let s0 = model.push(makeSuggestion("a"))
        let s1 = model.push(makeSuggestion("b"))
        model.dismiss(id: s0.id)
        #expect(model.slots.count == 1)
        #expect(model.slots.first?.id == s1.id)
    }

    @Test("Slot progress reflects elapsed fraction of the total duration")
    func slotProgressReflectsElapsed() {
        let slot = SuggestionStackModel.Slot(
            suggestion: makeSuggestion("p"),
            totalDuration: 10,
            remaining: 3,
            isPaused: false
        )
        #expect(abs(slot.progress - 0.7) < 0.0001)
    }

    @Test("Hovering one slot does not pause the others")
    func pauseIsScopedToSingleSlot() {
        let model = SuggestionStackModel()
        model.defaultDuration = 10
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let hovered = model.push(makeSuggestion("hover"), now: t0)
        let other = model.push(makeSuggestion("other"), now: t0)
        model.tick(now: t0.addingTimeInterval(1))
        model.pause(id: hovered.id)
        model.tick(now: t0.addingTimeInterval(5))
        let hoveredRemaining = model.slots.first(where: { $0.id == hovered.id })?.remaining ?? 0
        let otherRemaining = model.slots.first(where: { $0.id == other.id })?.remaining ?? 0
        #expect(hoveredRemaining > 8.5 && hoveredRemaining < 9.5)
        #expect(otherRemaining > 4.5 && otherRemaining < 5.5)
    }
}

@Suite("ConfigFile.UI suggestion notification fields")
struct ConfigFileUISuggestionTests {
    @Test("clampDuration enforces the 3–120 second range")
    func clampDurationBounds() {
        #expect(ConfigFileStore.Config.UI.clampDuration(0) == 3)
        #expect(ConfigFileStore.Config.UI.clampDuration(15) == 15)
        #expect(ConfigFileStore.Config.UI.clampDuration(999) == 120)
    }

    @Test("clampMaxVisible enforces 1–4")
    func clampMaxVisibleBounds() {
        #expect(ConfigFileStore.Config.UI.clampMaxVisible(0) == 1)
        #expect(ConfigFileStore.Config.UI.clampMaxVisible(2) == 2)
        #expect(ConfigFileStore.Config.UI.clampMaxVisible(99) == 4)
    }

    @Test("UI default decodes when fields are missing in JSON")
    func backwardCompatibleDefaults() throws {
        let json = Data(#"{"suggestion_card_corner":"bottom_trailing"}"#.utf8)
        let decoded = try JSONDecoder().decode(ConfigFileStore.Config.UI.self, from: json)
        #expect(decoded.suggestionAutoDismissSeconds == 15)
        #expect(decoded.suggestionMaxVisible == 4)
    }

    @Test("UI clamps out-of-range values on decode")
    func clampsOnDecode() throws {
        let json = Data(#"{"suggestion_card_corner":"bottom_trailing","suggestion_auto_dismiss_seconds":500,"suggestion_max_visible":99}"#.utf8)
        let decoded = try JSONDecoder().decode(ConfigFileStore.Config.UI.self, from: json)
        #expect(decoded.suggestionAutoDismissSeconds == 120)
        #expect(decoded.suggestionMaxVisible == 4)
    }
}
