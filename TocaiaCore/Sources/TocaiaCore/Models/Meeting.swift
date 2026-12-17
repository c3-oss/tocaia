import Foundation

public struct Meeting: Identifiable, Sendable, Hashable, Codable {
    public enum SummaryRecovery: String, Sendable, Codable {
        case generate, retry
    }

    public let id: UUID
    public var title: String
    public let startedAt: Date
    public let duration: TimeInterval
    public let participants: [String]
    public let inputContext: String?
    public let contextBrief: String?
    public let summaryRecovery: SummaryRecovery?
    public var summaryPending: Bool { summaryRecovery != nil }
    public let captureInterrupted: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        startedAt: Date,
        duration: TimeInterval,
        participants: [String] = [],
        inputContext: String? = nil,
        contextBrief: String? = nil,
        summaryRecovery: SummaryRecovery? = nil,
        captureInterrupted: Bool = false
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.duration = duration
        self.participants = participants
        self.inputContext = inputContext
        self.contextBrief = contextBrief
        self.summaryRecovery = summaryRecovery
        self.captureInterrupted = captureInterrupted
    }

    public init(from decoder: Decoder) throws {
        enum LegacyKeys: CodingKey { case summaryPending }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        let pending = try legacy.decodeIfPresent(Bool.self, forKey: .summaryPending) ?? false
        try self.init(
            id: values.decode(UUID.self, forKey: .id),
            title: values.decode(String.self, forKey: .title),
            startedAt: values.decode(Date.self, forKey: .startedAt),
            duration: values.decode(TimeInterval.self, forKey: .duration),
            participants: values.decode([String].self, forKey: .participants),
            inputContext: values.decodeIfPresent(String.self, forKey: .inputContext),
            contextBrief: values.decodeIfPresent(String.self, forKey: .contextBrief),
            summaryRecovery: values.decodeIfPresent(SummaryRecovery.self, forKey: .summaryRecovery)
                ?? (pending ? .retry : nil),
            captureInterrupted: values.decodeIfPresent(Bool.self, forKey: .captureInterrupted) ?? false
        )
    }
}

public struct MeetingDetail: Sendable, Hashable, Codable {
    public let meeting: Meeting
    public let decisions: [Decision]
    public let actionItems: [ActionItem]
    public let links: [LinkMention]
    public let transcript: [TranscriptSegment]
    public let screenshots: [MeetingScreenshot]

    public init(
        meeting: Meeting,
        decisions: [Decision] = [],
        actionItems: [ActionItem] = [],
        links: [LinkMention] = [],
        transcript: [TranscriptSegment] = [],
        screenshots: [MeetingScreenshot] = []
    ) {
        self.meeting = meeting
        self.decisions = decisions
        self.actionItems = actionItems
        self.links = links
        self.transcript = transcript
        self.screenshots = screenshots
    }
}

public struct Decision: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }
}

public struct ActionItem: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let assignee: String?
    public let text: String
    public let dueDate: Date?
    public var done: Bool

    public init(
        id: UUID = UUID(),
        assignee: String? = nil,
        text: String,
        dueDate: Date? = nil,
        done: Bool = false
    ) {
        self.id = id
        self.assignee = assignee
        self.text = text
        self.dueDate = dueDate
        self.done = done
    }
}

public struct LinkMention: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let origin: SuggestionOrigin
    public let title: String
    public let subtitle: String
    public let url: URL?

    public init(
        id: UUID = UUID(),
        origin: SuggestionOrigin,
        title: String,
        subtitle: String,
        url: URL? = nil
    ) {
        self.id = id
        self.origin = origin
        self.title = title
        self.subtitle = subtitle
        self.url = url
    }
}
