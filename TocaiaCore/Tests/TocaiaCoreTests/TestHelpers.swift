import Foundation
import TocaiaCore

enum TestPaths {
    static func echoMCP(file: StaticString = #filePath) -> URL? {
        var url = URL(fileURLWithPath: "\(file)")
        for _ in 0..<3 { url = url.deletingLastPathComponent() }
        let packageRoot = url
        let candidates: [URL] = [
            packageRoot.appendingPathComponent(".build/debug/echo-mcp"),
            packageRoot.appendingPathComponent(".build/arm64-apple-macosx/debug/echo-mcp"),
            packageRoot.appendingPathComponent(".build/x86_64-apple-macosx/debug/echo-mcp"),
        ]
        for candidate in candidates {
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        if let explicit = ProcessInfo.processInfo.environment["TOCAIA_ECHO_MCP"] {
            let url = URL(fileURLWithPath: explicit)
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    static func echoMCPDiagnostic(file: StaticString = #filePath) -> String {
        var url = URL(fileURLWithPath: "\(file)")
        for _ in 0..<3 { url = url.deletingLastPathComponent() }
        return "packageRoot=\(url.path)"
    }
}

final class CollectingMCPTelemetry: MCPTelemetry, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var lifecycle: [(server: String, event: MCPLifecycleEvent)] = []
    private(set) var tools: [(server: String, tool: String, latencyMS: Int, ok: Bool)] = []
    private(set) var stderrLines: [(server: String, line: String)] = []

    func recordLifecycle(server: String, event: MCPLifecycleEvent) {
        lock.withLock { lifecycle.append((server, event)) }
    }
    func recordTool(server: String, tool: String, latencyMS: Int, ok: Bool, detail: String?) {
        lock.withLock { tools.append((server, tool, latencyMS, ok)) }
    }
    func recordStderr(server: String, line: String) {
        lock.withLock { stderrLines.append((server, line)) }
    }

    func hasLifecycle(server: String, where predicate: (MCPLifecycleEvent) -> Bool) -> Bool {
        lock.withLock { lifecycle.contains { $0.server == server && predicate($0.event) } }
    }
}

func defaultConfig(name: String, executableURL: URL, arguments: [String] = []) -> MCPServerConfig {
    MCPServerConfig(
        name: name,
        executableURL: executableURL,
        arguments: arguments,
        environment: MCPDefaultConfigs.enrichedEnvironment(),
        allowedTools: nil,
        handshakeTimeout: 5,
        callTimeout: 5,
        maxRestarts: 0,
        restartWindow: 60
    )
}
