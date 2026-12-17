import SwiftUI

public struct AppCommands: Commands {
    @AppStorage(DebugVisibility.storageKey) private var debugEnabled: Bool = false

    public init() {}

    public var body: some Commands {
        CommandGroup(replacing: .newItem) {} // remove "New …"

        CommandMenu("commands.window_menu") {
            OpenWindowMenuItem(label: "commands.open_meetings", id: "meetings", key: "1")
            if debugEnabled {
                OpenWindowMenuItem(label: "commands.open_debug", id: "debug", key: "2")
            }
        }
    }
}

private struct OpenWindowMenuItem: View {
    let label: LocalizedStringKey
    let id: String
    let key: String
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(label) {
            openWindow(id: id)
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut(KeyEquivalent(Character(key)), modifiers: [.command, .shift])
    }
}

public enum DebugVisibility {
    public static let storageKey = "tocaia.debug.enabled"
}
