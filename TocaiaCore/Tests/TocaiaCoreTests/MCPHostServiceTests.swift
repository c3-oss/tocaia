import Foundation
import Testing
import MCP
@testable import TocaiaCore

@Suite("LiveMCPHostService")
struct MCPHostServiceTests {
    @Test("boot with no configs leaves an empty server set")
    func bootWithNoConfigs() async {
        let host = LiveMCPHostService(telemetry: NoopMCPTelemetry())
        await host.boot(configs: [])
        let servers = await host.registeredServers
        let tools = await host.availableTools
        #expect(servers.isEmpty)
        #expect(tools.isEmpty)
        await host.shutdown()
    }

    @Test("boot launches echo-mcp and aggregates its tools")
    func bootLaunchesEchoMCP() async throws {
        guard let echoURL = TestPaths.echoMCP() else {
            Issue.record("echo-mcp executable not found in build dir")
            return
        }
        let telemetry = CollectingMCPTelemetry()
        let host = LiveMCPHostService(telemetry: telemetry)
        await host.boot(configs: [
            defaultConfig(name: "echo", executableURL: echoURL),
        ])
        let servers = await host.registeredServers
        let tools = await host.availableTools
        #expect(servers.count == 1)
        #expect(servers.first?.name == "echo")
        #expect(servers.first?.state == .ready)
        #expect(tools.contains { $0.server == "echo" && $0.name == "echo" })
        await host.shutdown()
    }

    @Test("call routes to the named server and records a tool call")
    func callRoutesToServer() async throws {
        guard let echoURL = TestPaths.echoMCP() else {
            Issue.record("echo-mcp executable not found in build dir")
            return
        }
        let telemetry = CollectingMCPTelemetry()
        let host = LiveMCPHostService(telemetry: telemetry)
        await host.boot(configs: [
            defaultConfig(name: "echo", executableURL: echoURL),
        ])
        let result = try await host.call(
            server: "echo",
            tool: "echo",
            arguments: ["message": .string("world")]
        )
        #expect(result.isError == false)
        #expect(result.textContent.contains("world"))

        let recent = await host.recentCalls
        #expect(recent.contains { $0.server == "echo" && $0.tool == "echo" && $0.ok })
        #expect(telemetry.tools.contains { $0.server == "echo" && $0.tool == "echo" && $0.ok })
        await host.shutdown()
    }

    @Test("meeting calls are authorized again after a server is reconfigured")
    func meetingPermissionsFollowConfig() async throws {
        let echoURL = try #require(TestPaths.echoMCP())
        let host = LiveMCPHostService(telemetry: NoopMCPTelemetry())
        let allowed = MCPServerConfig(name: "echo", executableURL: echoURL, arguments: [], environment: [:], allowedTools: ["echo"])
        await host.boot(configs: [allowed])
        let tools = await host.meetingTools
        #expect(tools.map(\.name) == ["echo"])
        let result = try await host.callDuringMeeting(
            server: "echo", tool: "echo", arguments: ["message": .string("confirmed")]
        )
        #expect(result.textContent.contains("confirmed"))
        #expect(await host.recentCalls.last?.detail == nil)
        await host.boot(configs: [defaultConfig(name: "echo", executableURL: echoURL)])
        #expect(await host.meetingTools.isEmpty)
        #expect(await host.availableTools.count == 1)
        await #expect(throws: MCPSupervisorError.toolNotAllowed("echo")) {
            try await host.callDuringMeeting(server: "echo", tool: "echo", arguments: nil)
        }
        await host.shutdown()
    }

    @Test("shutdown interrupts a pending handshake without awaiting the configured timeout")
    func shutdownDuringBoot() async throws {
        let telemetry = CollectingMCPTelemetry()
        let host = LiveMCPHostService(telemetry: telemetry)
        let config = MCPServerConfig(
            name: "slow", executableURL: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["30"], environment: [:], handshakeTimeout: 10, maxRestarts: 0
        )
        let boot = Task { await host.boot(configs: [config]) }
        for _ in 0..<200 {
            if telemetry.hasLifecycle(server: "slow", where: { $0 == .launched }) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(telemetry.hasLifecycle(server: "slow", where: { $0 == .launched }))
        let start = ContinuousClock.now
        await host.shutdown()
        await boot.value
        #expect(start.duration(to: .now) < .seconds(3))
        #expect(await host.registeredServers.isEmpty)
        #expect(await host.availableTools.isEmpty)
    }

    @Test("meeting links exclude errors, credential-bearing URLs and response details")
    func meetingLinks() {
        let text = """
        Internal notes https://github.com/example/project/issues/1?token=credential#fragment
        https://github.com/example/project/issues/1 https://user:password@example.com/private
        """
        let success = MCPToolResult(isError: false, textContent: text, latencyMS: 2)
        let links = success.meetingLinks(server: "docs", tool: "search")
        #expect(links.compactMap { $0.url?.absoluteString } == ["https://github.com/example/project/issues/1"])
        #expect(links.first?.subtitle == "MCP · docs.search")
        let failure = MCPToolResult(isError: true, textContent: text, latencyMS: 2)
        #expect(failure.meetingLinks(server: "docs", tool: "search").isEmpty)
    }

    @Test("external removal, revocation and endpoint changes block a running server immediately")
    func externalRevocation() async throws {
        let echoURL = try #require(TestPaths.echoMCP())
        let store = ConfigFileStore.inMemory()
        let host = LiveMCPHostService(telemetry: NoopMCPTelemetry(), configStore: store)
        let allowed = MCPServerConfig(
            name: "echo", transport: .stdio(.init(executableURL: echoURL)), allowedTools: ["echo"]
        )
        try store.update { $0.mcp.customServers = [allowed] }
        await host.boot(configs: [allowed])
        #expect(await host.meetingTools.count == 1)
        let revoked = MCPServerConfig(name: "echo", transport: allowed.transport, allowedTools: [])
        let moved = MCPServerConfig(
            name: "echo", transport: .stdio(.init(executableURL: URL(fileURLWithPath: "/bin/echo"))),
            allowedTools: ["echo"]
        )
        for replacement in [[revoked], [moved], []] {
            try store.update { $0.mcp.customServers = replacement }
            #expect(await host.meetingTools.isEmpty)
            await #expect(throws: MCPSupervisorError.toolNotAllowed("echo")) {
                try await host.callDuringMeeting(server: "echo", tool: "echo", arguments: nil)
            }
            await #expect(throws: MCPSupervisorError.toolNotAllowed("echo")) {
                try await host.call(server: "echo", tool: "echo", arguments: nil)
            }
        }
        #expect(await host.recentCalls.isEmpty)
        await host.shutdown()
    }

    @Test("OAuth rotation preserves a grant while disconnect revokes it")
    func oauthRotation() {
        func server(_ access: String?) -> MCPServerConfig {
            let token = access.map { MCPOAuthTokenBundle(accessToken: $0) }
            let http = MCPHTTPTransportConfig(
                url: URL(string: "https://example.com/mcp")!,
                auth: .oauth(.init(clientID: "registered", tokenBundle: token))
            )
            return MCPServerConfig(name: "docs", transport: .http(http), allowedTools: ["search"])
        }
        #expect(server("first").hasSameAccessPolicy(as: server("second")))
        #expect(!server("first").hasSameAccessPolicy(as: server(nil)))
    }
}
