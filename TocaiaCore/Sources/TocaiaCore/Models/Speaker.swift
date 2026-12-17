import Foundation

public enum Speaker: Sendable, Hashable, Codable {
    case me
    case participant(name: String)

    public var displayName: String {
        switch self {
        case .me: return "You"
        case .participant(let name): return name
        }
    }

    public var isMe: Bool {
        if case .me = self { return true }
        return false
    }
}
