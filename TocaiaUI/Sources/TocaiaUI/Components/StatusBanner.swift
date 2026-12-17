import SwiftUI
import TocaiaCore

/// The "● Listening · Product Sync · 10:42" banner shown at the top of the
/// control window and in compact form inside the menu bar popover.
public struct StatusBanner: View {
    public enum Layout { case full, compact }

    let state: CaptureState
    let meetingTitle: String
    let meetingStartedAt: Date
    let layout: Layout
    let onAddKey: (() -> Void)?
    let onToggle: () -> Void

    public init(
        state: CaptureState,
        meetingTitle: String,
        meetingStartedAt: Date,
        layout: Layout = .full,
        onAddKey: (() -> Void)? = nil,
        onToggle: @escaping () -> Void = {}
    ) {
        self.state = state
        self.meetingTitle = meetingTitle
        self.meetingStartedAt = meetingStartedAt
        self.layout = layout
        self.onAddKey = onAddKey
        self.onToggle = onToggle
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(stateColor)
                .frame(width: 10, height: 10)
                .overlay(
                    Circle()
                        .stroke(stateColor.opacity(0.25), lineWidth: 4)
                        .blur(radius: 0.5)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(stateLabel)
                    .font(layout == .compact ? .headline : .title3)
                    .fontWeight(.semibold)
                Text("\(meetingTitle) • \(timeString)")
                    .font(layout == .compact ? .caption : .callout)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            if state == .paused, let onAddKey {
                Button("popover.idle.no_key.cta", action: onAddKey)
                    .buttonStyle(.borderedProminent)
                    .controlSize(layout == .compact ? .small : .regular)
                    .help("popover.idle.no_key.title")
                    .accessibilityHint(Text("popover.idle.no_key.title"))
            } else if state == .listening || state == .paused {
                Button(action: onToggle) {
                    Label(
                        state == .paused ? "status.resume" : "status.pause",
                        systemImage: state == .paused ? "play.fill" : "pause.fill"
                    )
                    .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.bordered)
                .controlSize(layout == .compact ? .small : .regular)
            }
        }
        .padding(layout == .compact ? 12 : 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var stateLabel: LocalizedStringKey {
        switch state {
        case .idle:                 return "status.idle"
        case .listening:            return "status.listening"
        case .processing:           return "status.processing"
        case .suggestionAvailable:  return "status.suggestion_available"
        case .paused:               return "status.paused"
        }
    }

    private var stateColor: Color {
        switch state {
        case .idle:                 return Color.secondary
        case .listening:            return Color.green
        case .processing:           return Color.orange
        case .suggestionAvailable:  return Color.accentColor
        case .paused:               return Color.secondary
        }
    }

    private var timeString: String {
        meetingStartedAt.formatted(.dateTime.hour().minute())
    }
}

#Preview("Full") {
    StatusBanner(state: .listening, meetingTitle: "Product Sync", meetingStartedAt: .now)
        .padding()
        .frame(width: 520)
}

#Preview("Compact") {
    StatusBanner(state: .listening, meetingTitle: "Product Sync", meetingStartedAt: .now, layout: .compact)
        .padding()
        .frame(width: 320)
}
