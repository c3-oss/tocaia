import SwiftUI

public enum TocaiaAppearance: String, CaseIterable, Sendable {
    case system
    case light
    case dark

    public static let storageKey = "tocaia.appearance.mode"

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

public struct AppearanceRoot<Content: View>: View {
    @AppStorage(TocaiaAppearance.storageKey) private var raw: String = TocaiaAppearance.system.rawValue
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        let mode = TocaiaAppearance(rawValue: raw) ?? .system
        content.preferredColorScheme(mode.colorScheme)
    }
}
