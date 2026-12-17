import AppKit
import Testing
import TocaiaCore
@testable import TocaiaUI

@MainActor
@Suite("Suggestion shortcuts", .serialized)
struct SuggestionShortcutTests {
    private func withMeeting(
        stub: Bool = false,
        _ check: (AppState, SuggestionPanelController) async throws -> [String]
    ) async throws {
        _ = NSApplication.shared
        let suite = "tocaia.shortcuts.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let hideAll: any HideAllController = stub ? StubHideAllController() : LiveHideAllController(defaults: defaults)
        let state = AppState(
            audio: StubAudioCaptureService(), transcript: StubTranscriptService(),
            telemetry: StubDebugTelemetryStore(), permissions: StubPermissionStore(),
            hideAll: hideAll
        )
        let controller = SuggestionPanelController()
        controller.attach(to: state)
        defer { controller.detach() }
        await state.startMeeting(title: "Shortcuts")
        let expected = try await check(state, controller)
        await state.stopMeeting()
        let digest = await state.suggestionFeedback.acceptedSuggestionDigest(limit: 10)
        #expect(digest.accepted.map(\.title).sorted() == expected.sorted())
    }

    private func card(_ title: String) -> Suggestion {
        Suggestion(origin: .llm, title: title, body: "Test")
    }

    @Test("Hide all invalidates the stack before the next shortcut and allows fresh cards")
    func immediateHide() async throws {
        try await withMeeting { state, controller in
            for _ in 0..<2 {
                controller.show(suggestion: card("Old"), state: state)
                try #require(controller.model.top != nil)
                state.hideAll.hideAll()
                #expect(controller.model.slots.isEmpty)
                #expect(state.activeSuggestionCard == nil)
                controller.accept(state: state)
            }
            controller.show(suggestion: card("New"), state: state)
            controller.accept(state: state)
            return ["New"]
        }
    }

    @Test("A panel ordered out by AppKit cannot receive feedback")
    func hiddenPanel() async throws {
        try await withMeeting { state, controller in
            controller.show(suggestion: card("Hidden"), state: state)
            let panel = try #require(NSApp.windows.compactMap { $0 as? SuggestionPanel }.first { $0.isVisible })
            panel.orderOut(nil)
            controller.accept(state: state)
            #expect(!panel.isVisible)
            return []
        }
    }

    @Test("Each press marks only the visible top card and an empty stack ignores repeats")
    func repeatedAccept() async throws {
        try await withMeeting { state, controller in
            controller.show(suggestion: card("First"), state: state)
            controller.show(suggestion: card("Second"), state: state)
            try #require(state.activeSuggestionCard?.title == "Second")
            controller.accept(state: state)
            #expect(state.activeSuggestionCard?.title == "First")
            controller.accept(state: state)
            controller.accept(state: state)
            #expect(state.activeSuggestionCard == nil)
            return ["First", "Second"]
        }
    }

    @Test("A visibility change discards queued cards and preserves the first new one",
          arguments: [false, true], [false, true])
    func queuedSuggestions(stealth: Bool, stub: Bool) async throws {
        try await withMeeting(stub: stub) { state, controller in
            controller.show(suggestion: card("Visible"), state: state)
            state.suggestions.simulate(card("Queued"))
            if stealth {
                state.hideAll.setStealth(true)
                state.suggestions.simulate(card("During Stealth"))
                controller.show(suggestion: card("Suppressed"), state: state)
            } else {
                state.hideAll.hideAll()
            }
            #expect(controller.model.slots.isEmpty)
            controller.accept(state: state)
            if stealth { state.hideAll.setStealth(false) }
            state.suggestions.simulate(card("Fresh"))
            for _ in 0..<100 {
                if state.activeSuggestionCard?.title == "Fresh" { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(controller.model.slots.map(\.suggestion.title) == ["Fresh"])
            controller.accept(state: state)
            return ["Fresh"]
        }
    }
}
