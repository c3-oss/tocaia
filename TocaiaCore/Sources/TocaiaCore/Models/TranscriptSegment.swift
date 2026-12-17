import Foundation

public struct TranscriptSegment: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let timestamp: Date
    public let speaker: Speaker
    public let text: String
    public let isFinal: Bool

    public var hasFinalText: Bool {
        isFinal && text.contains { !$0.isWhitespace }
    }

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        speaker: Speaker,
        text: String,
        isFinal: Bool = true
    ) {
        self.id = id
        self.timestamp = timestamp
        self.speaker = speaker
        self.text = text
        self.isFinal = isFinal
    }
}
