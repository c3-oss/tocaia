import Foundation

public enum SuggestionOrigin: String, Sendable, Codable, Hashable, CaseIterable {
    case github
    case gitlab
    case jira
    case markdown
    case pastMeeting
    case document
    case llm

    public var label: String {
        switch self {
        case .github:      return "GitHub"
        case .gitlab:      return "GitLab"
        case .jira:        return "Jira"
        case .markdown:    return "Markdown"
        case .pastMeeting: return "Past meeting"
        case .document:    return "Document"
        case .llm:         return "Assistant"
        }
    }

    public var systemImage: String {
        switch self {
        case .github:      return "chevron.left.forwardslash.chevron.right"
        case .gitlab:      return "ant.circle.fill"
        case .jira:        return "rhombus.fill"
        case .markdown:    return "doc.text"
        case .pastMeeting: return "calendar"
        case .document:    return "doc.richtext"
        case .llm:         return "sparkles"
        }
    }
}
