import SwiftUI

public struct KeyboardShortcutHint: View {
    let glyphs: String

    public init(_ glyphs: String) {
        self.glyphs = glyphs
    }

    public var body: some View {
        Text(glyphs)
            .font(.system(.callout, design: .default))
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }
}

#Preview {
    KeyboardShortcutHint("⌃⌥⌘H").padding()
}
