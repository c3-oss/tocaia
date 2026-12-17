import Foundation

public struct MeetingScreenshot: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let capturedAt: Date
    public let triggerPhrase: String?
    public let ocrText: String
    public let imagePath: String?

    public init(
        id: UUID = UUID(),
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
}
