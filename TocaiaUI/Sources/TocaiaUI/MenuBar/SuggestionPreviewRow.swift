import SwiftUI
import TocaiaCore

public struct SuggestionPreviewRow: View {
    let suggestion: Suggestion
    let onActivate: () -> Void

    public init(_ suggestion: Suggestion, onActivate: @escaping () -> Void = {}) {
        self.suggestion = suggestion
        self.onActivate = onActivate
    }

    public var body: some View {
        Button(action: onActivate) {
            HStack(spacing: 10) {
                OriginIcon(origin: suggestion.origin, size: 28)
                Text(suggestion.title)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 12)
                Text(relativeTime)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.popoverRow)
    }

    private var relativeTime: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: suggestion.timestamp, relativeTo: .now)
    }
}
