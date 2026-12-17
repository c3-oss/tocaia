import SwiftUI
import TocaiaCore

public struct OriginIcon: View {
    let origin: SuggestionOrigin
    let size: CGFloat

    public init(origin: SuggestionOrigin, size: CGFloat = 36) {
        self.origin = origin
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(tint.opacity(0.14))
            Image(systemName: origin.systemImage)
                .font(.system(size: size * 0.50, weight: .regular))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }

    private var tint: Color {
        switch origin {
        case .github:      return .primary
        case .gitlab:      return .orange
        case .jira:        return .blue
        case .markdown:    return .indigo
        case .pastMeeting: return .teal
        case .document:    return .blue
        case .llm:         return .purple
        }
    }
}

#Preview {
    HStack(spacing: 12) {
        ForEach(SuggestionOrigin.allCases, id: \.self) { origin in
            OriginIcon(origin: origin)
        }
    }
    .padding()
}
