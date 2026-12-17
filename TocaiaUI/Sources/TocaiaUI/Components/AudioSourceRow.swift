import SwiftUI
import TocaiaCore

public struct AudioSourceRow: View {
    let source: AudioSource
    let level: Double

    public init(source: AudioSource, level: Double) {
        self.source = source
        self.level = level
    }

    public var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                    )
                Image(systemName: iconName)
                    .font(.system(size: 16, weight: .regular))
                    .foregroundStyle(.primary)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(source.kind == .microphone ? "debug.audio.microphone" : "debug.audio.system")
                    .font(.callout)
                    .fontWeight(.medium)
                Text(source.deviceName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .layoutPriority(1)

            Spacer(minLength: 12)

            AudioMeter(level: level)
                .frame(width: 260)
        }
    }

    private var iconName: String {
        switch source.kind {
        case .microphone: return "mic.fill"
        case .system:     return "speaker.wave.2.fill"
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        AudioSourceRow(source: .init(id: "mic", kind: .microphone, label: "Microphone (Input)", deviceName: "MacBook Pro Microphone"), level: 0.7)
        AudioSourceRow(source: .init(id: "sys", kind: .system, label: "System Audio (Output)", deviceName: "Internal Output (Core Audio)"), level: 0.6)
    }
    .padding()
    .frame(width: 600)
}
