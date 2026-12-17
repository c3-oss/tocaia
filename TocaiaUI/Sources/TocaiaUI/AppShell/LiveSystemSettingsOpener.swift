import AppKit
import Foundation
import TocaiaCore

public final class LiveSystemSettingsOpener: SystemSettingsOpener, @unchecked Sendable {
    public init() {}

    public func open(_ kind: PermissionKind) {
        let path: String
        switch kind {
        case .microphone:
            path = "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"
        case .systemAudio:
            path = "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
        case .screenCapture:
            path = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        }
        if let url = URL(string: path) {
            NSWorkspace.shared.open(url)
        }
    }
}
