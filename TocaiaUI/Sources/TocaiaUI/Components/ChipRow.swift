import SwiftUI

public struct Chip: View {
    let systemImage: String
    let text: LocalizedStringKey

    public init(systemImage: String, text: LocalizedStringKey) {
        self.systemImage = systemImage
        self.text = text
    }

    public var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color(nsColor: .controlBackgroundColor), in: Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

public struct ChipRow: View {
    let chips: [(systemImage: String, text: LocalizedStringKey)]

    public init(_ chips: [(systemImage: String, text: LocalizedStringKey)]) {
        self.chips = chips
    }

    public var body: some View {
        HStack(spacing: 10) {
            ForEach(chips.indices, id: \.self) { i in
                Chip(systemImage: chips[i].systemImage, text: chips[i].text)
            }
        }
    }
}

#Preview {
    ChipRow([
        ("brain", "Model: Deepgram Nova-3"),
        ("globe", "Language: pt-BR / en"),
        ("clock", "STT latency: 420 ms"),
    ])
    .padding()
}
