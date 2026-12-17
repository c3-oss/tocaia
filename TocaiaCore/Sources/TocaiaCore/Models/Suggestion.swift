import Foundation

public struct Suggestion: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let origin: SuggestionOrigin
    public let title: String
    public let body: String
    public let badge: String?
    public let primaryURL: URL?
    public let timestamp: Date
    public let reason: String?

    public init(
        id: UUID = UUID(),
        origin: SuggestionOrigin,
        title: String,
        body: String,
        badge: String? = nil,
        primaryURL: URL? = nil,
        timestamp: Date = .now,
        reason: String? = nil
    ) {
        self.id = id
        self.origin = origin
        self.title = title
        self.body = body
        self.badge = badge
        self.primaryURL = primaryURL
        self.timestamp = timestamp
        self.reason = reason
    }
}
