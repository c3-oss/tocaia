import Foundation
import SwiftData

@Model
public final class MeetingRecord {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var startedAt: Date
    public var endedAt: Date?
    public var summaryPending: Bool = false
    public var captureInterrupted: Bool = false
    var captureOwnerPID: Int32?
    public var inputContext: String?
    public var contextBrief: String?
    public var participants: [String]

    @Relationship(deleteRule: .cascade, inverse: \TranscriptSegmentRecord.meeting)
    public var segments: [TranscriptSegmentRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \DecisionRecord.meeting)
    public var decisions: [DecisionRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \ActionItemRecord.meeting)
    public var actionItems: [ActionItemRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \LinkMentionRecord.meeting)
    public var links: [LinkMentionRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \ScreenshotRecord.meeting)
    public var screenshots: [ScreenshotRecord] = []

    public init(
        id: UUID,
        title: String,
        startedAt: Date,
        endedAt: Date? = nil,
        inputContext: String? = nil,
        contextBrief: String? = nil,
        participants: [String] = []
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.inputContext = inputContext
        self.contextBrief = contextBrief
        self.participants = participants
    }

    var estimatedCaptureEnd: Date {
        max(
            startedAt,
            segments.lazy.map(\.timestamp).max() ?? startedAt,
            screenshots.lazy.map(\.capturedAt).max() ?? startedAt
        )
    }

    public func toDomain(capturing: Bool = false) -> Meeting {
        let interrupted = endedAt == nil && !capturing
        let end = endedAt ?? (capturing ? .now : estimatedCaptureEnd)
        let recovery: Meeting.SummaryRecovery?
        if summaryPending {
            recovery = .retry
        } else if interrupted && segments.contains(where: { $0.toDomain().hasFinalText }) {
            recovery = .generate
        } else {
            recovery = nil
        }
        return Meeting(
            id: id,
            title: title,
            startedAt: startedAt,
            duration: max(0, end.timeIntervalSince(startedAt)),
            participants: participants,
            inputContext: inputContext,
            contextBrief: contextBrief,
            summaryRecovery: recovery,
            captureInterrupted: captureInterrupted || interrupted
        )
    }
}

@Model
public final class TranscriptSegmentRecord {
    @Attribute(.unique) public var id: UUID
    public var timestamp: Date
    public var speakerKind: String
    public var speakerName: String?
    public var text: String
    public var isFinal: Bool
    public var meeting: MeetingRecord?

    public init(
        id: UUID,
        timestamp: Date,
        speakerKind: String,
        speakerName: String?,
        text: String,
        isFinal: Bool
    ) {
        self.id = id
        self.timestamp = timestamp
        self.speakerKind = speakerKind
        self.speakerName = speakerName
        self.text = text
        self.isFinal = isFinal
    }

    public convenience init(_ segment: TranscriptSegment) {
        let kind: String
        let name: String?
        switch segment.speaker {
        case .me:
            kind = "me"
            name = nil
        case .participant(let participantName):
            kind = "participant"
            name = participantName
        }
        self.init(
            id: segment.id,
            timestamp: segment.timestamp,
            speakerKind: kind,
            speakerName: name,
            text: segment.text,
            isFinal: segment.isFinal
        )
    }

    public func toDomain() -> TranscriptSegment {
        let speaker: Speaker = speakerKind == "me"
            ? .me
            : .participant(name: speakerName ?? "Others")
        return TranscriptSegment(
            id: id,
            timestamp: timestamp,
            speaker: speaker,
            text: text,
            isFinal: isFinal
        )
    }
}

@Model
public final class DecisionRecord {
    @Attribute(.unique) public var id: UUID
    public var text: String
    public var meeting: MeetingRecord?

    public init(id: UUID, text: String) {
        self.id = id
        self.text = text
    }

    public convenience init(_ decision: Decision) {
        self.init(id: decision.id, text: decision.text)
    }

    public func toDomain() -> Decision {
        Decision(id: id, text: text)
    }
}

@Model
public final class ActionItemRecord {
    @Attribute(.unique) public var id: UUID
    public var assignee: String?
    public var text: String
    public var dueDate: Date?
    public var done: Bool
    public var meeting: MeetingRecord?

    public init(
        id: UUID,
        assignee: String?,
        text: String,
        dueDate: Date?,
        done: Bool
    ) {
        self.id = id
        self.assignee = assignee
        self.text = text
        self.dueDate = dueDate
        self.done = done
    }

    public convenience init(_ item: ActionItem) {
        self.init(
            id: item.id,
            assignee: item.assignee,
            text: item.text,
            dueDate: item.dueDate,
            done: item.done
        )
    }

    public func toDomain() -> ActionItem {
        ActionItem(
            id: id,
            assignee: assignee,
            text: text,
            dueDate: dueDate,
            done: done
        )
    }
}

@Model
public final class LinkMentionRecord {
    @Attribute(.unique) public var id: UUID
    public var originRaw: String
    public var title: String
    public var subtitle: String
    public var urlString: String?
    public var meeting: MeetingRecord?

    public init(
        id: UUID,
        originRaw: String,
        title: String,
        subtitle: String,
        urlString: String?
    ) {
        self.id = id
        self.originRaw = originRaw
        self.title = title
        self.subtitle = subtitle
        self.urlString = urlString
    }

    public convenience init(_ link: LinkMention) {
        self.init(
            id: link.id,
            originRaw: link.origin.rawValue,
            title: link.title,
            subtitle: link.subtitle,
            urlString: link.url?.absoluteString
        )
    }

    public func toDomain() -> LinkMention {
        let origin = SuggestionOrigin(rawValue: originRaw) ?? .document
        let url = urlString.flatMap(URL.init(string:))
        return LinkMention(
            id: id,
            origin: origin,
            title: title,
            subtitle: subtitle,
            url: url
        )
    }
}

@Model
public final class ScreenshotRecord {
    @Attribute(.unique) public var id: UUID
    public var capturedAt: Date
    public var triggerPhrase: String?
    public var ocrText: String
    public var imagePath: String?
    public var meeting: MeetingRecord?

    public init(
        id: UUID,
        capturedAt: Date,
        triggerPhrase: String?,
        ocrText: String,
        imagePath: String?
    ) {
        self.id = id
        self.capturedAt = capturedAt
        self.triggerPhrase = triggerPhrase
        self.ocrText = ocrText
        self.imagePath = imagePath
    }

    public convenience init(_ screenshot: MeetingScreenshot) {
        self.init(
            id: screenshot.id,
            capturedAt: screenshot.capturedAt,
            triggerPhrase: screenshot.triggerPhrase,
            ocrText: screenshot.ocrText,
            imagePath: screenshot.imagePath
        )
    }

    public func toDomain() -> MeetingScreenshot {
        MeetingScreenshot(
            id: id,
            capturedAt: capturedAt,
            triggerPhrase: triggerPhrase,
            ocrText: ocrText,
            imagePath: imagePath
        )
    }
}

@Model
public final class SuggestionFeedbackRecord {
    @Attribute(.unique) public var id: UUID
    public var suggestionID: UUID
    public var meetingID: UUID?
    public var acceptedAt: Date
    public var originRaw: String
    public var title: String
    public var body: String
    public var reason: String?
    public var badge: String?
    public var primaryURLString: String?
    public var acceptCount: Int = 1

    public init(
        id: UUID,
        suggestionID: UUID,
        meetingID: UUID?,
        acceptedAt: Date,
        originRaw: String,
        title: String,
        body: String,
        reason: String?,
        badge: String?,
        primaryURLString: String?,
        acceptCount: Int
    ) {
        self.id = id
        self.suggestionID = suggestionID
        self.meetingID = meetingID
        self.acceptedAt = acceptedAt
        self.originRaw = originRaw
        self.title = title
        self.body = body
        self.reason = reason
        self.badge = badge
        self.primaryURLString = primaryURLString
        self.acceptCount = acceptCount
    }

    public convenience init(_ feedback: SuggestionFeedback) {
        self.init(
            id: feedback.id,
            suggestionID: feedback.suggestionID,
            meetingID: feedback.meetingID,
            acceptedAt: feedback.acceptedAt,
            originRaw: feedback.origin.rawValue,
            title: feedback.title,
            body: feedback.body,
            reason: feedback.reason,
            badge: feedback.badge,
            primaryURLString: feedback.primaryURL?.absoluteString,
            acceptCount: feedback.acceptCount
        )
    }

    public func toDomain() -> SuggestionFeedback {
        SuggestionFeedback(
            id: id,
            suggestionID: suggestionID,
            meetingID: meetingID,
            acceptedAt: acceptedAt,
            origin: SuggestionOrigin(rawValue: originRaw) ?? .document,
            title: title,
            body: body,
            reason: reason,
            badge: badge,
            primaryURL: primaryURLString.flatMap(URL.init(string:)),
            acceptCount: acceptCount
        )
    }
}
