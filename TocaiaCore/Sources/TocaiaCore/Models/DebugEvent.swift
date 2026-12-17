import Foundation

public enum DebugEventStatus: String, Sendable, Codable, Hashable {
    case ok
    case warning
    case error
    case info
}

public struct DebugEvent: Identifiable, Sendable, Hashable, Codable {
    public let id: UUID
    public let timestamp: Date
    public let source: String
    public let message: String
    public let latencyMS: Int?
    public let status: DebugEventStatus

    public init(
        id: UUID = UUID(),
        timestamp: Date,
        source: String,
        message: String,
        latencyMS: Int? = nil,
        status: DebugEventStatus = .info
    ) {
        self.id = id
        self.timestamp = timestamp
        self.source = source
        self.message = message
        self.latencyMS = latencyMS
        self.status = status
    }
}
