import Foundation
import MCP

protocol MCPSupervising: Actor {
    nonisolated var config: MCPServerConfig { get }
    var state: MCPSupervisorState { get }
    var tools: [MCPToolDescriptor] { get }
    var lastError: String? { get }

    func start() async throws
    func stop(graceful: Bool) async
    func callTool(_ name: String, arguments: [String: MCP.Value]?) async throws -> MCPToolResult
    func refreshTools() async throws
}

extension MCPSupervising {
    func snapshot() -> (MCPServerSnapshot, [MCPToolDescriptor]) {
        let active = state == .ready ? tools : []
        return (MCPServerSnapshot(
            name: config.name, state: state, toolCount: active.count, lastError: lastError
        ), active)
    }

    func callDuringMeeting(_ name: String, arguments: [String: MCP.Value]?) async throws -> MCPToolResult {
        guard let tool = tools.first(where: { $0.name == name }),
              MCPReadOnlyToolFilter.permits(tool, on: config) else {
            throw MCPSupervisorError.toolNotAllowed(name)
        }
        return try await callTool(name, arguments: arguments)
    }

    func performToolCall(
        _ name: String,
        arguments: [String: MCP.Value]?,
        client: MCP.Client?,
        telemetry: any MCPTelemetry
    ) async throws -> MCPToolResult {
        guard state == .ready, let client else { throw MCPSupervisorError.serverNotReady }
        if let allowed = config.allowedTools, !allowed.contains(name) {
            telemetry.recordTool(server: config.name, tool: name, latencyMS: 0, ok: false, detail: "tool_not_allowed")
            throw MCPSupervisorError.toolNotAllowed(name)
        }
        let started = Date()
        do {
            try Task.checkCancellation()
            let context: RequestContext<CallTool.Result> = try await client.callTool(
                name: name, arguments: arguments, meta: nil
            )
            let cancel: @Sendable () async -> Void = { [requestID = context.requestID] in
                try? await client.cancelRequest(requestID, reason: "Tocaia call cancelled")
            }
            let response = try await withTaskCancellationHandler {
                try await withTimeout(
                    seconds: config.callTimeout,
                    onTimeout: { MCPSupervisorError.callTimeout },
                    onTimeoutCleanup: cancel
                ) {
                    try await context.value
                }
            } onCancel: {
                Task { await cancel() }
            }
            let latencyMS = Int(Date().timeIntervalSince(started) * 1000)
            let text = response.content.compactMap { block -> String? in
                switch block {
                case .text(let text, _, _): return text
                case .resourceLink(let uri, let name, _, _, _, _): return "[\(name)] \(uri)"
                default: return nil
                }
            }.joined(separator: "\n")
            let isError = response.isError ?? false
            telemetry.recordTool(
                server: config.name, tool: name, latencyMS: latencyMS,
                ok: !isError, detail: isError ? "tool_error" : nil
            )
            return MCPToolResult(isError: isError, textContent: text, latencyMS: latencyMS)
        } catch {
            telemetry.recordTool(
                server: config.name, tool: name, latencyMS: Int(Date().timeIntervalSince(started) * 1000),
                ok: false, detail: error is CancellationError ? "cancelled" : "call_failed"
            )
            throw error
        }
    }

    func discoverTools(client: MCP.Client) async throws -> [MCPToolDescriptor] {
        try await withTimeout(
            seconds: config.handshakeTimeout,
            onTimeout: { MCPSupervisorError.handshakeTimeout },
            onTimeoutCleanup: { await client.disconnect() }
        ) { [config] in
            try await MCPToolDiscovery.collect(config: config) { cursor in
                try await client.listTools(cursor: cursor)
            }
        }
    }
}

enum MCPToolDiscovery {
    static func collect(
        config: MCPServerConfig,
        page: @Sendable (String?) async throws -> ([Tool], String?)
    ) async throws -> [MCPToolDescriptor] {
        var collected: [MCPToolDescriptor] = []
        var seenCursors: Set<String> = []
        var seenNames: Set<String> = []
        var cursor: String?
        for _ in 0..<32 {
            try Task.checkCancellation()
            let (chunk, next) = try await page(cursor)
            guard chunk.count <= 512 - seenNames.count else {
                throw MCPSupervisorError.transport("tool_limit")
            }
            for tool in chunk {
                guard seenNames.insert(tool.name).inserted else {
                    throw MCPSupervisorError.transport("duplicate_tool")
                }
                if let allowed = config.allowedTools, !allowed.contains(tool.name) { continue }
                collected.append(MCPToolDescriptor(
                    server: config.name, name: tool.name, title: tool.title, description: tool.description,
                    inputSchemaJSON: try JSONEncoder().encode(tool.inputSchema),
                    readOnlyHint: tool.annotations.destructiveHint == true ? false : tool.annotations.readOnlyHint
                ))
            }
            guard let next else { return collected }
            guard seenCursors.insert(next).inserted else {
                throw MCPSupervisorError.transport("duplicate_cursor")
            }
            cursor = next
        }
        throw MCPSupervisorError.transport("page_limit")
    }
}
