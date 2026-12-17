import Foundation
import Testing
@testable import TocaiaCore

@Suite("LivePermissionStore")
struct LivePermissionStoreTests {
    @Test("screen capture is undetermined before the user has requested it")
    func screenCaptureStartsUndetermined() async {
        let defaults = isolatedDefaults()
        let store = LivePermissionStore(defaults: defaults)
        let statuses = await store.statuses
        let screen = statuses.first(where: { $0.kind == .screenCapture })
        if screen?.grant != .granted {
            #expect(screen?.grant == .undetermined)
        }
    }

    @Test("screen capture flips to denied only after request() runs")
    func screenCaptureFlipsAfterRequest() async {
        let defaults = isolatedDefaults()
        defaults.set(true, forKey: "tocaia.permissions.screenCapture.requested")
        let store = LivePermissionStore(defaults: defaults)
        let statuses = await store.statuses
        let screen = statuses.first(where: { $0.kind == .screenCapture })
        if screen?.grant != .granted {
            #expect(screen?.grant == .denied)
        }
    }

    private func isolatedDefaults() -> UserDefaults {
        let suiteName = "tocaia-tests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return .standard
        }
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }
}
