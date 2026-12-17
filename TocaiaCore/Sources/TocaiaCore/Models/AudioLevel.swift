import Foundation

public struct AudioLevel: Sendable, Hashable, Codable {
    public let source: AudioSourceKind
    public let value: Float
    public let timestamp: Date

    public init(source: AudioSourceKind, value: Float, timestamp: Date = .now) {
        self.source = source
        self.value = max(0, min(1, value))
        self.timestamp = timestamp
    }
}
