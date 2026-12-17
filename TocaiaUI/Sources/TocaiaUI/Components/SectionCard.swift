import SwiftUI

public struct SectionCard<Content: View>: View {
    private let title: LocalizedStringKey?
    private let trailing: AnyView?
    @ViewBuilder private let content: () -> Content

    public init(
        _ title: LocalizedStringKey? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.trailing = nil
        self.content = content
    }

    public init<Trailing: View>(
        _ title: LocalizedStringKey?,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.trailing = AnyView(trailing())
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title {
                HStack {
                    Text(title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                    Spacer()
                    trailing
                }
            }
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

#Preview {
    SectionCard("Audio sources") {
        Text("Body content")
            .foregroundStyle(.secondary)
    }
    .padding()
    .frame(width: 520)
}
