import Foundation
import MCP
import TocaiaCore

final class StderrMCPTelemetry: MCPTelemetry, @unchecked Sendable {
    func recordLifecycle(server: String, event: MCPLifecycleEvent) {
        CLI.stderr("mcp[\(server)] lifecycle=\(event)")
    }
    func recordTool(server: String, tool: String, latencyMS: Int, ok: Bool, detail: String?) {
        CLI.stderr("mcp[\(server)] tool=\(tool) ok=\(ok) \(latencyMS)ms")
    }
    func recordStderr(server: String, line: String) {
        CLI.stderr("mcp[\(server)] stderr: \(line)")
    }
}

enum MCPHostBootstrap {
    enum BootError: Error, CustomStringConvertible {
        case scratchDirFailed(String)
        case npxMissing
        case timeout(server: String)
        case failed(server: String, reason: String)

        var description: String {
            switch self {
            case .scratchDirFailed(let m):  return "could not create scratch dir: \(m)"
            case .npxMissing:               return "npx not found on PATH (install Node.js)"
            case .timeout(let s):           return "MCP server '\(s)' did not become ready"
            case .failed(let s, let r):     return "MCP server '\(s)' failed: \(r)"
            }
        }
    }

    static func filesystemConfig(scratchDir: String) throws -> MCPServerConfig {
        do {
            try FileManager.default.createDirectory(
                atPath: scratchDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw BootError.scratchDirFailed(error.localizedDescription)
        }
        guard let npx = MCPDefaultConfigs.which("npx") else {
            throw BootError.npxMissing
        }
        return MCPServerConfig(
            name: "filesystem",
            executableURL: URL(fileURLWithPath: npx),
            arguments: ["--no-install", "@modelcontextprotocol/server-filesystem", scratchDir],
            environment: MCPDefaultConfigs.enrichedEnvironment(),
            allowedTools: MCPDefaultConfigs.filesystemReadOnlyTools
        )
    }

    static func boot(
        configs: [MCPServerConfig],
        telemetry: any MCPTelemetry,
        configStore: ConfigFileStore? = nil
    ) async throws -> LiveMCPHostService {
        let host = LiveMCPHostService(telemetry: telemetry, configStore: configStore)
        await withTaskCancellationHandler {
            if !Task.isCancelled { await host.boot(configs: configs) }
        } onCancel: {
            Task { await host.shutdown() }
        }
        if Task.isCancelled {
            await host.shutdown()
            throw CancellationError()
        }

        let servers = await host.registeredServers
        if !servers.contains(where: { $0.state == .ready }), let server = servers.first {
            await host.shutdown()
            if case .failed(let reason) = server.state {
                throw BootError.failed(server: server.name, reason: reason)
            }
            throw BootError.timeout(server: server.name)
        }
        return host
    }
}
