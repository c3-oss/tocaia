import SwiftUI

public struct PopoverRowButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        PopoverRowLabel(configuration: configuration)
    }
}

private struct PopoverRowLabel: View {
    let configuration: ButtonStyle.Configuration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(background)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.08), value: isHovered)
            .animation(.easeOut(duration: 0.06), value: configuration.isPressed)
    }

    private var background: Color {
        if configuration.isPressed {
            return Color.accentColor.opacity(0.30)
        }
        if isHovered {
            return Color.accentColor.opacity(0.15)
        }
        return .clear
    }
}

public extension ButtonStyle where Self == PopoverRowButtonStyle {
    static var popoverRow: PopoverRowButtonStyle { PopoverRowButtonStyle() }
}
