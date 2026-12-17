import AppKit
import TocaiaUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var suggestionPanelController: SuggestionPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let state = AppStateBridge.shared.state else { return }
        suggestionPanelController = SuggestionPanelController(configStore: state.configStore)
        suggestionPanelController?.attach(to: AppStateBridge.shared)
        state.bootstrap()

        guard !state.isStubMode else { return }
        HotkeyBinder.installGlobalHotkeys(state: AppStateBridge.shared)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(registerWindow), name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(unregisterWindow), name: NSWindow.willCloseNotification, object: nil)
        for window in NSApp.windows where window.isVisible && window.canBecomeKey {
            register(window)
        }
    }

    @objc private func registerWindow(_ note: Notification) {
        if let window = note.object as? NSWindow { register(window) }
    }

    private func register(_ window: NSWindow) {
        guard window.identifier?.rawValue.contains("_bootstrap") != true else { return }
        (AppStateBridge.shared.state?.hideAll as? LiveHideAllController)?.register(window)
    }

    @objc private func unregisterWindow(_ note: Notification) {
        guard let window = note.object as? NSWindow else { return }
        (AppStateBridge.shared.state?.hideAll as? LiveHideAllController)?.unregister(window)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        suggestionPanelController?.detach()
        guard let state = AppStateBridge.shared.state else {
            return .terminateNow
        }
        Task { @MainActor in
            await state.shutdown()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
