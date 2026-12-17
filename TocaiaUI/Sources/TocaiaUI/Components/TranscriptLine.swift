import SwiftUI
import TocaiaCore

public struct TranscriptLine: View {
    let segment: TranscriptSegment

    public init(_ segment: TranscriptSegment) {
        self.segment = segment
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(timeString)
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)

            speakerLabel

            Text(segment.text)
                .font(.callout)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .opacity(segment.isFinal ? 1.0 : 0.6)
    }

    @ViewBuilder
    private var speakerLabel: some View {
        if segment.speaker.isMe {
            Text("transcript.you")
                .font(.callout)
                .fontWeight(.semibold)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.20), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .foregroundStyle(Color.accentColor)
        } else {
            Text("\(segment.speaker.displayName):")
                .font(.callout)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
        }
    }

    private var rowBackground: Color {
        segment.speaker.isMe ? Color.accentColor.opacity(0.08) : Color.clear
    }

    private var timeString: String {
        segment.timestamp.formatted(.dateTime.hour().minute())
    }
}

#Preview {
    VStack(spacing: 4) {
        TranscriptLine(.init(timestamp: .now, speaker: .participant(name: "Ana"),
                             text: "We need to revisit the data retention policy for the new feature."))
        TranscriptLine(.init(timestamp: .now, speaker: .me,
                             text: "Concordo. Também precisamos considerar o impacto no compliance."))
        TranscriptLine(.init(timestamp: .now, speaker: .participant(name: "Bruno"),
                             text: "Can we connect this with the export metrics endpoint?"))
    }
    .padding()
    .frame(width: 640)
}
