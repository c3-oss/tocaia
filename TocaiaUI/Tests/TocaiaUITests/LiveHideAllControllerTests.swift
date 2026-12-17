import AppKit
import Testing
@testable import TocaiaUI

@MainActor
@Suite("Window privacy")
struct LiveHideAllControllerTests {
    @Test("Hide works after a window is manually reopened")
    func repeatedHide() throws {
        let window = makeWindow()
        defer { window.orderOut(nil) }
        let controller = LiveHideAllController()
        controller.register(window)
        for _ in 0..<2 {
            window.orderFrontRegardless()
            try #require(window.isVisible)
            controller.hideAll()
            #expect(!window.isVisible)
        }
    }

    @Test("Leaving stealth restores only its live windows")
    func independentSnapshots() throws {
        let suite = "tocaia.window.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let controller = LiveHideAllController(defaults: defaults)
        let hidden = makeWindow()
        let closed = makeWindow()
        let restore = makeWindow()
        defer {
            for window in [hidden, closed, restore] { window.orderOut(nil) }
        }

        controller.register(hidden)
        hidden.orderFrontRegardless()
        controller.hideAll()
        for window in [closed, restore] {
            controller.register(window)
            window.orderFrontRegardless()
        }
        controller.setStealth(true)
        #expect(!restore.isVisible)
        controller.unregister(closed)
        controller.hideAll()
        controller.setStealth(false)
        #expect(restore.isVisible)
        #expect(!closed.isVisible)
        #expect(!hidden.isVisible)
    }

    private func makeWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 20, y: 20, width: 10, height: 10),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        return window
    }
}
