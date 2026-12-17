import Foundation

public enum MCPLifecycleEvent: Sendable, Equatable {
    case launched
    case ready(toolCount: Int)
    case crashed(reason: String)
    case restartScheduled(delay: TimeInterval)
    case failed(String)
    case stopped
}

public protocol MCPTelemetry: AnyObject, Sendable {
    func recordLifecycle(server: String, event: MCPLifecycleEvent)
    func recordTool(server: String, tool: String, latencyMS: Int, ok: Bool, detail: String?)
    func recordStderr(server: String, line: String)
}

public final class NoopMCPTelemetry: MCPTelemetry, @unchecked Sendable {
    public init() {}
    public func recordLifecycle(server: String, event: MCPLifecycleEvent) {}
    public func recordTool(server: String, tool: String, latencyMS: Int, ok: Bool, detail: String?) {}
    public func recordStderr(server: String, line: String) {}
}
