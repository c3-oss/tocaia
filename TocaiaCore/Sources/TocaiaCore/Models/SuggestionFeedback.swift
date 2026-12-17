import Foundation

public struct SuggestionFeedback: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let suggestionID: Suggestion.ID
    public let meetingID: Meeting.ID?
    public let acceptedAt: Date
    public let origin: SuggestionOrigin
    public let title: String
    public let body: String
    public let reason: String?
    public let badge: String?
    public let primaryURL: URL?
    public let acceptCount: Int

    public init(
        id: UUID = UUID(),
        suggestionID: Suggestion.ID,
        meetingID: Meeting.ID? = nil,
        acceptedAt: Date = .now,
        origin: SuggestionOrigin,
        title: String,
        body: String,
        reason: String? = nil,
        badge: String? = nil,
        primaryURL: URL? = nil,
        acceptCount: Int = 1
    ) {
        self.id = id
        self.suggestionID = suggestionID
        self.meetingID = meetingID
        self.acceptedAt = acceptedAt
        self.origin = origin
        self.title = title
        self.body = body
        self.reason = reason
        self.badge = badge
        self.primaryURL = primaryURL
        self.acceptCount = acceptCount
    }

    public init(suggestion: Suggestion, meetingID: Meeting.ID? = nil, acceptedAt: Date = .now, acceptCount: Int = 1) {
        self.init(
            suggestionID: suggestion.id,
            meetingID: meetingID,
            acceptedAt: acceptedAt,
            origin: suggestion.origin,
            title: suggestion.title,
            body: suggestion.body,
            reason: suggestion.reason,
            badge: suggestion.badge,
            primaryURL: suggestion.primaryURL,
            acceptCount: acceptCount
        )
    }
}

public struct SuggestionPreferenceDigest: Sendable, Hashable, Codable {
    public let accepted: [SuggestionFeedback]
    public let countsByOrigin: [SuggestionOrigin: Int]

    public init(
        accepted: [SuggestionFeedback] = [],
        countsByOrigin: [SuggestionOrigin: Int] = [:]
    ) {
        self.accepted = accepted
        self.countsByOrigin = countsByOrigin
    }

    public var isEmpty: Bool {
        accepted.isEmpty && countsByOrigin.isEmpty
    }
}
