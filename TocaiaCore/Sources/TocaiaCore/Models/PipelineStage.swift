import Foundation

public enum PipelineStageKind: String, Sendable, Codable, Hashable, CaseIterable {
    case audio
    case stt
    case agent
    case tools
    case ui
}

public enum PipelineHealth: String, Sendable, Codable, Hashable {
    case ok
    case warning
    case error
}

public struct PipelineStageStatus: Identifiable, Sendable, Hashable, Codable {
    public var id: PipelineStageKind { kind }
    public let kind: PipelineStageKind
    public let health: PipelineHealth
    public let detail: String

    public init(kind: PipelineStageKind, health: PipelineHealth, detail: String) {
        self.kind = kind
        self.health = health
        self.detail = detail
    }
}
