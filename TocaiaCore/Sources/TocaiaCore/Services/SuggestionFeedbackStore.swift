import Foundation

public protocol SuggestionFeedbackStore: AnyObject, Sendable {
    func recordAcceptedSuggestion(_ suggestion: Suggestion, meetingID: Meeting.ID?) async throws
    func acceptedSuggestionDigest(limit: Int) async -> SuggestionPreferenceDigest
    func consolidateAcceptedFeedback(maxRetained: Int) async
}

enum SuggestionConsolidation {
    private enum Key: Hashable {
        case resource(SuggestionOrigin, String, Meeting.ID?)
        case title(SuggestionOrigin, String, Meeting.ID)
    }

    private static func mergeKey(_ item: SuggestionFeedback, forDigest: Bool) -> Key? {
        if let url = item.primaryURL?.absoluteString, !url.isEmpty {
            if forDigest { return .resource(item.origin, url, nil) }
            guard let owner = item.meetingID else { return nil }
            return .resource(item.origin, url, owner)
        }
        guard let owner = item.meetingID else { return nil }
        let title = item.title.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        guard !title.isEmpty else { return nil }
        return .title(item.origin, title, owner)
    }

    private static func merge(_ items: [SuggestionFeedback], forDigest: Bool) -> [SuggestionFeedback] {
        var merged: [SuggestionFeedback] = []
        var indexByKey: [Key: Int] = [:]
        for item in items {
            let key = mergeKey(item, forDigest: forDigest)
            guard let key, let slot = indexByKey[key] else {
                if let key { indexByKey[key] = merged.count }
                merged.append(item)
                continue
            }
            let newest = merged[slot]
            merged[slot] = SuggestionFeedback(
                id: newest.id,
                suggestionID: newest.suggestionID,
                meetingID: newest.meetingID == item.meetingID ? newest.meetingID : nil,
                acceptedAt: newest.acceptedAt,
                origin: newest.origin,
                title: newest.title,
                body: newest.body,
                reason: newest.reason,
                badge: newest.badge,
                primaryURL: newest.primaryURL,
                acceptCount: newest.acceptCount + item.acceptCount
            )
        }
        return merged
    }

    static func digest(_ items: [SuggestionFeedback], limit: Int) -> SuggestionPreferenceDigest {
        let merged = merge(items, forDigest: true)
        let counts = merged.reduce(into: [SuggestionOrigin: Int]()) { result, item in
            result[item.origin, default: 0] += 1
        }
        return SuggestionPreferenceDigest(accepted: Array(merged.prefix(max(0, limit))), countsByOrigin: counts)
    }

    static func consolidate(_ items: [SuggestionFeedback], maxRetained: Int) -> [SuggestionFeedback] {
        let merged = merge(items, forDigest: false)
        let bounded = max(0, maxRetained)
        guard merged.count > bounded else { return merged }
        let kept = merged
            .sorted { lhs, rhs in
                if lhs.acceptCount != rhs.acceptCount { return lhs.acceptCount > rhs.acceptCount }
                return lhs.acceptedAt > rhs.acceptedAt
            }
            .prefix(bounded)
        return kept.sorted { $0.acceptedAt > $1.acceptedAt }
    }
}

public actor StubSuggestionFeedbackStore: SuggestionFeedbackStore {
    private var accepted: [SuggestionFeedback] = []

    public init() {}

    public func recordAcceptedSuggestion(_ suggestion: Suggestion, meetingID: Meeting.ID?) async throws {
        var acceptCount = 1
        if let index = accepted.firstIndex(where: { $0.suggestionID == suggestion.id && $0.meetingID == meetingID }) {
            acceptCount = accepted.remove(at: index).acceptCount
        }
        accepted.insert(SuggestionFeedback(suggestion: suggestion, meetingID: meetingID, acceptCount: acceptCount), at: 0)
    }

    public func acceptedSuggestionDigest(limit: Int) async -> SuggestionPreferenceDigest {
        SuggestionConsolidation.digest(accepted, limit: limit)
    }

    public func consolidateAcceptedFeedback(maxRetained: Int) async {
        accepted = SuggestionConsolidation.consolidate(accepted, maxRetained: maxRetained)
    }
}
