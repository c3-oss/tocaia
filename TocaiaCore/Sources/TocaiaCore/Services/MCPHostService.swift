import Foundation
import os
import MCP

public protocol MCPHostService: AnyObject, Sendable {
    var registeredServers: [MCPServerSnapshot] { get async }
    var availableTools: [MCPToolDescriptor] { get async }
    var meetingTools: [MCPToolDescriptor] { get async }
    var recentCalls: [MCPToolCallRecord] { get async }

    func serversStream() -> AsyncStream<[MCPServerSnapshot]>
    func toolsStream() -> AsyncStream<[MCPToolDescriptor]>
    func recentCallsStream() -> AsyncStream<MCPToolCallRecord>

    func call(
        server: String,
        tool: String,
        arguments: [String: MCP.Value]?
    ) async throws -> MCPToolResult

    func callDuringMeeting(
        server: String,
        tool: String,
        arguments: [String: MCP.Value]?
    ) async throws -> MCPToolResult

    func boot(
        configs: [MCPServerConfig],
        oauthURLOpener: (@Sendable (URL) -> Void)?
    ) async

    func shutdown() async
}

public extension MCPHostService {
    var meetingTools: [MCPToolDescriptor] { get async { [] } }

    func callDuringMeeting(
        server: String,
        tool: String,
        arguments: [String: MCP.Value]?
    ) async throws -> MCPToolResult {
        throw MCPSupervisorError.toolNotAllowed(tool)
    }

    func boot(configs: [MCPServerConfig]) async {
        await boot(configs: configs, oauthURLOpener: nil)
    }
}

public final class LiveMCPHostService: MCPHostService, @unchecked Sendable {
    private let upstream: any MCPTelemetry
    private let configStore: ConfigFileStore?
    private var transition: Task<Void, Never>?
    private var generation = UUID()
    private let lock = OSAllocatedUnfairLock()
    private var supervisors: [String: any MCPSupervising] = [:]
    private var builtIns: Set<MCPServerConfig> = []
    private var snapshots: [String: MCPServerSnapshot] = [:]
    private var toolsByServer: [String: [MCPToolDescriptor]] = [:]
    private var nextRefreshID: UInt64 = 0
    private var refreshIDs: [String: UInt64] = [:]
    private var recentCallsBuffer: [MCPToolCallRecord] = []
    private static let recentCallsCap = 50

    private let serversBroadcast = Broadcast<[MCPServerSnapshot]>()
    private let toolsBroadcast = Broadcast<[MCPToolDescriptor]>()
    private let recentCallsBroadcast = Broadcast<MCPToolCallRecord>()
    private let log = Logger(subsystem: "app.tocaia.Tocaia", category: "mcp.host")

    public init(telemetry: any MCPTelemetry, configStore: ConfigFileStore? = nil) {
        self.configStore = configStore
        self.upstream = telemetry
    }

    public var registeredServers: [MCPServerSnapshot] {
        get async {
            lock.withLock { snapshots.values.sorted { $0.name < $1.name } }
        }
    }

    public var availableTools: [MCPToolDescriptor] {
        get async { visibleTools(forMeeting: false) }
    }

    public var meetingTools: [MCPToolDescriptor] {
        get async { visibleTools(forMeeting: true) }
    }

    private func visibleTools(forMeeting: Bool) -> [MCPToolDescriptor] {
        let custom = configStore?.current.mcp.customServers
        return lock.withLock {
            flattenedTools().filter { tool in
                guard let config = supervisors[tool.server]?.config,
                      isAuthorized(config, custom: custom) else { return false }
                return !forMeeting || MCPReadOnlyToolFilter.permits(tool, on: config)
            }
        }
    }

    private func isAuthorized(_ config: MCPServerConfig, custom: [MCPServerConfig]?) -> Bool {
        guard let custom, !builtIns.contains(config) else { return true }
        guard let current = custom.first(where: { $0.name == config.name }) else { return false }
        return config.hasSameAccessPolicy(as: current)
    }

    public var recentCalls: [MCPToolCallRecord] {
        get async {
            lock.withLock { recentCallsBuffer }
        }
    }

    public func serversStream() -> AsyncStream<[MCPServerSnapshot]> {
        serversBroadcast.subscribe()
    }

    public func toolsStream() -> AsyncStream<[MCPToolDescriptor]> {
        toolsBroadcast.subscribe()
    }

    public func recentCallsStream() -> AsyncStream<MCPToolCallRecord> {
        recentCallsBroadcast.subscribe()
    }

    public func boot(
        configs: [MCPServerConfig],
        oauthURLOpener: (@Sendable (URL) -> Void)? = nil
    ) async {
        await replaceServers(configs, oauthURLOpener: oauthURLOpener)
    }

    public func shutdown() async {
        await replaceServers([], oauthURLOpener: nil)
    }

    private func replaceServers(
        _ configs: [MCPServerConfig],
        oauthURLOpener: (@Sendable (URL) -> Void)?
    ) async {
        let epoch = UUID()
        let next: Task<Void, Never>? = lock.withLock {
            guard configs.isEmpty || !Task.isCancelled else { return nil }
            generation = epoch
            let old = supervisors
            supervisors = [:]
            snapshots = [:]
            refreshIDs = [:]
            toolsByServer = [:]
            let previous = transition
            let next = Task {
                // Disconnect pending handshakes before joining the previous boot.
                await withTaskGroup(of: Void.self) { group in
                    for supervisor in old.values {
                        group.addTask {
                            let ready = await supervisor.state == .ready
                            await supervisor.stop(graceful: ready)
                        }
                    }
                }
                await previous?.value
                guard !configs.isEmpty, self.isCurrent(epoch) else { return }
                await self.startServers(configs, oauthURLOpener: oauthURLOpener, epoch: epoch)
            }
            transition = next
            return next
        }
        guard let next else { return }
        republishState()
        await next.value
    }

    private func startServers(
        _ configs: [MCPServerConfig],
        oauthURLOpener: (@Sendable (URL) -> Void)?,
        epoch: UUID
    ) async {
        let defaults = configStore == nil ? [] : MCPDefaultConfigs.bootSet()
        let custom = configStore?.current.mcp.customServers
        let active = lock.withLock {
            builtIns = Set(defaults)
            return configs.filter { isAuthorized($0, custom: custom) }
        }

        let relay = ClosureMCPTelemetry(
            onLifecycle: { [weak self] server, event in
                guard let self, self.isCurrent(epoch) else { return }
                self.upstream.recordLifecycle(server: server, event: event)
                self.scheduleServerRefresh(name: server, epoch: epoch)
            },
            onTool: { [weak self] server, tool, latencyMS, ok, detail in
                guard let self, self.isCurrent(epoch) else { return }
                self.upstream.recordTool(
                    server: server, tool: tool,
                    latencyMS: latencyMS, ok: ok, detail: detail
                )
                self.appendToolCall(MCPToolCallRecord(
                    server: server,
                    tool: tool,
                    startedAt: Date().addingTimeInterval(-Double(latencyMS) / 1000.0),
                    latencyMS: latencyMS,
                    ok: ok,
                    detail: detail
                ), epoch: epoch)
            },
            onStderr: { [weak self] server, line in
                guard let self, self.isCurrent(epoch) else { return }
                self.upstream.recordStderr(server: server, line: line)
            }
        )

        let freshSupervisors: [String: any MCPSupervising] = active.reduce(into: [:]) { acc, config in
            guard acc[config.name] == nil else { return }
            switch config.transport {
            case .stdio:
                acc[config.name] = MCPStdioSupervisor(config: config, telemetry: relay)
            case .http(let http):
                acc[config.name] = MCPHTTPSupervisor(
                    config: config,
                    httpConfig: http,
                    telemetry: relay,
                    oauthURLOpener: oauthURLOpener,
                    configStore: configStore
                )
            }
        }
        let freshSnapshots: [String: MCPServerSnapshot] = active.reduce(into: [:]) { acc, config in
            acc[config.name] = MCPServerSnapshot(name: config.name, state: .idle, toolCount: 0)
        }
        let published = lock.withLock {
            guard generation == epoch else { return false }
            supervisors = freshSupervisors
            snapshots = freshSnapshots
            return true
        }
        guard published else { return }
        republishState()

        await withTaskGroup(of: Void.self) { group in
            for supervisor in freshSupervisors.values {
                group.addTask { await supervisor.startIfIdle() }
            }
        }

        for name in freshSupervisors.keys {
            await refreshServer(name: name, epoch: epoch)
        }
    }

    private func isCurrent(_ epoch: UUID) -> Bool {
        lock.withLock { generation == epoch }
    }

    public func callDuringMeeting(
        server: String,
        tool: String,
        arguments: [String: MCP.Value]?
    ) async throws -> MCPToolResult {
        try await dispatch(server: server, tool: tool, arguments: arguments, forMeeting: true)
    }

    public func call(
        server: String,
        tool: String,
        arguments: [String: MCP.Value]?
    ) async throws -> MCPToolResult {
        try await dispatch(server: server, tool: tool, arguments: arguments, forMeeting: false)
    }

    private func dispatch(
        server: String,
        tool: String,
        arguments: [String: MCP.Value]?,
        forMeeting: Bool
    ) async throws -> MCPToolResult {
        let custom = configStore?.current.mcp.customServers
        let (epoch, supervisor) = try lock.withLock {
            guard let supervisor = supervisors[server] else {
                throw MCPSupervisorError.toolNotFound("\(server)/\(tool)")
            }
            guard isAuthorized(supervisor.config, custom: custom) else {
                throw MCPSupervisorError.toolNotAllowed(tool)
            }
            return (generation, supervisor)
        }
        let result: MCPToolResult
        if forMeeting {
            result = try await supervisor.callDuringMeeting(tool, arguments: arguments)
        } else {
            result = try await supervisor.callTool(tool, arguments: arguments)
        }
        guard isCurrent(epoch) else { throw CancellationError() }
        return result
    }

    private func scheduleServerRefresh(name: String, epoch: UUID) {
        Task { [weak self] in
            await self?.refreshServer(name: name, epoch: epoch)
        }
    }

    private func refreshServer(name: String, epoch: UUID) async {
        let (refreshID, current) = lock.withLock {
            nextRefreshID += 1
            return (nextRefreshID, generation == epoch ? supervisors[name] : nil)
        }
        guard let current else { return }
        let (snapshot, tools) = await current.snapshot()
        lock.withLock {
            guard generation == epoch, refreshID > refreshIDs[name, default: 0] else { return }
            refreshIDs[name] = refreshID
            snapshots[name] = snapshot
            toolsByServer[name] = tools
        }
        republishState()
    }

    private func appendToolCall(_ record: MCPToolCallRecord, epoch: UUID) {
        lock.withLock {
            guard generation == epoch else { return }
            recentCallsBuffer.append(record)
            if recentCallsBuffer.count > Self.recentCallsCap {
                recentCallsBuffer.removeFirst(recentCallsBuffer.count - Self.recentCallsCap)
            }
            recentCallsBroadcast.send(record)
        }
    }

    private func republishState() {
        lock.withLock {
            serversBroadcast.send(snapshots.values.sorted { $0.name < $1.name })
            toolsBroadcast.send(flattenedTools())
        }
    }

    private func flattenedTools() -> [MCPToolDescriptor] {
        toolsByServer.values
            .flatMap { $0 }
            .sorted { lhs, rhs in
                if lhs.server != rhs.server { return lhs.server < rhs.server }
                return lhs.name < rhs.name
            }
    }

    public func summary() -> (ready: Int, total: Int, callsLastMinute: Int) {
        lock.withLock {
            let total = snapshots.count
            let ready = snapshots.values.filter { $0.state == .ready }.count
            let cutoff = Date().addingTimeInterval(-60)
            let recent = recentCallsBuffer.reduce(0) { $0 + ($1.startedAt >= cutoff ? 1 : 0) }
            return (ready, total, recent)
        }
    }
}

private extension MCPSupervising {
    func startIfIdle() async {
        guard state == .idle else { return }
        try? await start()
    }
}

public final class StubMCPHostService: MCPHostService, @unchecked Sendable {
    private let serversBroadcast = Broadcast<[MCPServerSnapshot]>()
    private let toolsBroadcast = Broadcast<[MCPToolDescriptor]>()
    private let recentCallsBroadcast = Broadcast<MCPToolCallRecord>()

    private let stubServers: [MCPServerSnapshot] = [
        MCPServerSnapshot(name: "filesystem", state: .ready, toolCount: 3),
        MCPServerSnapshot(name: "ripgrep", state: .ready, toolCount: 1),
    ]
    private let stubTools: [MCPToolDescriptor] = [
        MCPToolDescriptor(server: "filesystem", name: "list_directory"),
        MCPToolDescriptor(server: "filesystem", name: "read_file"),
        MCPToolDescriptor(server: "filesystem", name: "search_files"),
        MCPToolDescriptor(server: "ripgrep", name: "search"),
    ]
    private let stubCalls: [MCPToolCallRecord] = [
        MCPToolCallRecord(
            server: "ripgrep", tool: "search",
            startedAt: Date().addingTimeInterval(-12), latencyMS: 812, ok: true
        ),
        MCPToolCallRecord(
            server: "filesystem", tool: "list_directory",
            startedAt: Date().addingTimeInterval(-3), latencyMS: 28, ok: true
        ),
    ]

    public init() {}

    public var registeredServers: [MCPServerSnapshot] { get async { stubServers } }
    public var availableTools: [MCPToolDescriptor] { get async { stubTools } }
    public var recentCalls: [MCPToolCallRecord] { get async { stubCalls } }

    public func serversStream() -> AsyncStream<[MCPServerSnapshot]> {
        AsyncStream { continuation in
            continuation.yield(stubServers)
            continuation.finish()
        }
    }
    public func toolsStream() -> AsyncStream<[MCPToolDescriptor]> {
        AsyncStream { continuation in
            continuation.yield(stubTools)
            continuation.finish()
        }
    }
    public func recentCallsStream() -> AsyncStream<MCPToolCallRecord> {
        AsyncStream { continuation in
            for call in stubCalls {
                continuation.yield(call)
            }
            continuation.finish()
        }
    }

    public func call(
        server: String,
        tool: String,
        arguments: [String: MCP.Value]?
    ) async throws -> MCPToolResult {
        MCPToolResult(isError: false, textContent: "stub", latencyMS: 5)
    }

    public func boot(
        configs: [MCPServerConfig],
        oauthURLOpener: (@Sendable (URL) -> Void)? = nil
    ) async {}

    public func shutdown() async {}
}

final class ClosureMCPTelemetry: MCPTelemetry, @unchecked Sendable {
    typealias LifecycleHandler = @Sendable (_ server: String, _ event: MCPLifecycleEvent) -> Void
    typealias ToolHandler = @Sendable (
        _ server: String, _ tool: String,
        _ latencyMS: Int, _ ok: Bool, _ detail: String?
    ) -> Void
    typealias StderrHandler = @Sendable (_ server: String, _ line: String) -> Void

    private let onLifecycle: LifecycleHandler
    private let onTool: ToolHandler
    private let onStderr: StderrHandler

    init(
        onLifecycle: @escaping LifecycleHandler,
        onTool: @escaping ToolHandler,
        onStderr: @escaping StderrHandler
    ) {
        self.onLifecycle = onLifecycle
        self.onTool = onTool
        self.onStderr = onStderr
    }

    func recordLifecycle(server: String, event: MCPLifecycleEvent) {
        onLifecycle(server, event)
    }

    func recordTool(
        server: String, tool: String,
        latencyMS: Int, ok: Bool, detail: String?
    ) {
        onTool(server, tool, latencyMS, ok, detail)
    }

    func recordStderr(server: String, line: String) {
        onStderr(server, line)
    }
}
