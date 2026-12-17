import Foundation

public struct DebugSTTConnection: Sendable, Hashable, Identifiable {
    public enum State: String, Sendable, Hashable {
        case idle
        case connected
        case failed
    }

    public var id: String { source }
    public let source: String
    public let state: State
    public let lastError: String?

    public init(source: String, state: State, lastError: String? = nil) {
        self.source = source
        self.state = state
        self.lastError = lastError
    }
}
