import SwiftUI
import TocaiaCore

public struct SuggestionCountdown: Sendable {
    public let total: TimeInterval
    public let remaining: TimeInterval
    public let isPaused: Bool

    public init(total: TimeInterval, remaining: TimeInterval, isPaused: Bool) {
        self.total = total
        self.remaining = remaining
        self.isPaused = isPaused
    }

    public var progress: Double {
        guard total > 0 else { return 0 }
        return max(0, min(1, 1 - remaining / total))
    }
}

public struct SuggestionCardView: View {
    let suggestion: Suggestion
    let isStubMode: Bool
    private let countdown: () -> SuggestionCountdown?
    let onPrimary: () -> Void
    let onUseful: () -> Void
    let onDismiss: () -> Void
    let onHoverChange: (Bool) -> Void

    @State private var isDismissHovered = false

    public init(
        suggestion: Suggestion,
        isStubMode: Bool = false,
        countdown: @autoclosure @escaping () -> SuggestionCountdown? = nil,
        onPrimary: @escaping () -> Void,
        onUseful: @escaping () -> Void,
        onDismiss: @escaping () -> Void,
        onHoverChange: @escaping (Bool) -> Void = { _ in }
    ) {
        self.suggestion = suggestion
        self.isStubMode = isStubMode
        self.countdown = countdown
        self.onPrimary = onPrimary
        self.onUseful = onUseful
        self.onDismiss = onDismiss
        self.onHoverChange = onHoverChange
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                header

                Text(suggestion.title)
                    .font(.headline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)

                Text(suggestion.body)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                if let badge = suggestion.badge {
                    Text(badge)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }

                HStack(spacing: 8) {
                    if suggestion.primaryURL != nil {
                        Button(action: onPrimary) {
                            Text(primaryActionLabel)
                                .padding(.horizontal, 4)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isStubMode)
                        .controlSize(.regular)
                        .accessibilityLabel(Text(primaryActionLabel))
                        .accessibilityHint(Text("suggestion.action.hint"))
                        .accessibilityIdentifier("suggestion.primary")
                    }

                    usefulButton

                    Spacer()
                }
                .padding(.top, 4)
            }
            .padding(16)

            SuggestionCountdownBar(current: countdown)
        }
        .frame(width: 340, alignment: .topLeading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("suggestion.card.label"))
        .accessibilityValue(Text(verbatim: "\(suggestion.title). \(suggestion.body)"))
        .accessibilityIdentifier("suggestion.card")
        .onHover { hovering in
            onHoverChange(hovering)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            OriginIcon(origin: suggestion.origin, size: 30)
            VStack(alignment: .leading, spacing: 0) {
                Text(suggestion.origin.label)
                    .font(.callout)
                    .fontWeight(.semibold)
                Text(relativeTime)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isStubMode {
                StubModeCornerBadge()
            }
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isDismissHovered ? Color.primary : Color.secondary)
                    .padding(4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isDismissHovered
                                  ? Color.primary.opacity(0.12)
                                  : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(isDismissHovered
                                          ? Color.primary.opacity(0.20)
                                          : Color.clear,
                                          lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isDismissHovered = hovering
                }
            }
            .accessibilityLabel(Text("suggestion.dismiss"))
            .accessibilityIdentifier("suggestion.dismiss")
        }
    }

    private var relativeTime: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: suggestion.timestamp, relativeTo: .now)
    }

    private var usefulButtonBase: some View {
        Button(action: onUseful) {
            Label("suggestion.useful", systemImage: "hand.thumbsup")
                .padding(.horizontal, 4)
        }
        .controlSize(.regular)
        .accessibilityLabel(Text("suggestion.useful"))
        .accessibilityHint(Text("suggestion.useful.hint"))
        .accessibilityIdentifier("suggestion.useful")
    }

    @ViewBuilder
    private var usefulButton: some View {
        if suggestion.primaryURL == nil {
            usefulButtonBase.buttonStyle(.borderedProminent)
        } else {
            usefulButtonBase.buttonStyle(.bordered)
        }
    }

    private var primaryActionLabel: LocalizedStringKey {
        switch suggestion.origin {
        case .github:      return "suggestion.action.view_github"
        case .gitlab:      return "suggestion.action.view_gitlab"
        case .jira:        return "suggestion.action.view_jira"
        case .markdown:    return "suggestion.action.open_doc"
        case .pastMeeting: return "suggestion.action.open_meeting"
        case .document:    return "suggestion.action.open_doc"
        case .llm:         return "suggestion.action.open_doc"
        }
    }
}

private struct SuggestionCountdownBar: View {
    let current: () -> SuggestionCountdown?

    private func countdownAccessibilityValue(_ countdown: SuggestionCountdown) -> String {
        let seconds = Int(ceil(countdown.remaining))
        let key = countdown.isPaused
            ? "suggestion.countdown.paused"
            : "suggestion.countdown.remaining"
        return String(format: String(localized: String.LocalizationValue(key)), seconds)
    }

    var body: some View {
        if let countdown = current() {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.05))
                    Rectangle()
                        .fill(countdown.isPaused ? Color.secondary : Color.accentColor)
                        .frame(width: proxy.size.width * (1 - countdown.progress))
                        .animation(.linear(duration: 0.12), value: countdown.progress)
                }
            }
            .frame(height: 3)
            .accessibilityIdentifier("suggestion.countdown")
            .accessibilityValue(Text(verbatim: countdownAccessibilityValue(countdown)))
        }
    }
}

#Preview {
    SuggestionCardView(
        suggestion: MockData.featuredSuggestion,
        countdown: SuggestionCountdown(total: 15, remaining: 9, isPaused: false),
        onPrimary: {},
        onUseful: {},
        onDismiss: {}
    )
    .padding(40)
    .background(Color.gray.opacity(0.2))
}
