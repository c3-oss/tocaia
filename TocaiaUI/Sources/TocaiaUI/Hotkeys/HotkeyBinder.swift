import AppKit
import Foundation
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    public static let hideAll = Self("hideAll", initial: .init(.h, modifiers: [.control, .option, .command]))
    public static let acceptSuggestion = Self("acceptSuggestion", initial: .init(.return, modifiers: [.control, .option, .command]))
}

@MainActor
public enum HotkeyBinder {
    public static func installGlobalHotkeys(state: AppStateBridge) {
        KeyboardShortcuts.onKeyDown(for: .hideAll) {
            state.state?.hideAll.hideAll()
        }
        KeyboardShortcuts.onKeyDown(for: .acceptSuggestion) {
            guard let appState = state.state else { return }
            SuggestionPanelController.shared?.accept(state: appState)
        }
    }
}
