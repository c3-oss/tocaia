import AppKit
import Observation
import TocaiaCore

@MainActor
@Observable
public final class LiveHideAllController: HideAllController {
    public static let stealthDefaultsKey = "tocaia.stealth.enabled"

    private let defaults: UserDefaults
    private let windows = NSHashTable<NSWindow>.weakObjects()
    private let restore = NSHashTable<NSWindow>.weakObjects()

    @ObservationIgnored public weak var observer: (any HideAllObserver)?
    public private(set) var isHidden = false
    public private(set) var isStealth: Bool

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isStealth = defaults.bool(forKey: Self.stealthDefaultsKey)
    }

    public func setStealth(_ enabled: Bool) {
        let wasStealth = isStealth
        if wasStealth != enabled {
            isStealth = enabled
            defaults.set(enabled, forKey: Self.stealthDefaultsKey)
            if enabled { restore.removeAllObjects() }
        }
        if enabled {
            hideAll()
        } else {
            revealAll()
            if wasStealth { observer?.didLeaveStealth() }
        }
    }

    public func register(_ window: NSWindow) {
        windows.add(window)
    }

    public func unregister(_ window: NSWindow) {
        windows.remove(window)
        restore.remove(window)
    }

    public func hideAll() {
        isHidden = true
        observer?.didHideAll()
        for window in windows.allObjects where window.isVisible {
            restore.add(window)
            window.orderOut(nil)
        }
    }

    public func revealAll() {
        let snapshot = restore.allObjects
        restore.removeAllObjects()
        for window in snapshot where !window.isVisible {
            window.orderFront(nil)
        }
        isHidden = false
    }
}
