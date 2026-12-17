import Foundation
import Testing
import MCP
@testable import TocaiaCore

@Suite("MCPStdioSupervisor")
struct MCPSupervisorTests {
    @Test("handshake succeeds against echo-mcp fixture")
    func handshakeSucceeds() async throws {
        guard let echoURL = TestPaths.echoMCP() else {
            Issue.record("echo-mcp executable not found. \(TestPaths.echoMCPDiagnostic())")
            return
        }
        let telemetry = CollectingMCPTelemetry()
        let supervisor = MCPStdioSupervisor(
            config: defaultConfig(name: "echo", executableURL: echoURL),
            telemetry: telemetry
        )
        try await supervisor.start()
        let state = await supervisor.state
        let tools = await supervisor.tools
        #expect(state == .ready)
        #expect(tools.count == 1)
        #expect(tools.first?.name == "echo")
        #expect(telemetry.hasLifecycle(server: "echo") { event in
            if case .ready = event { return true }
            return false
        })
        await supervisor.stop()
    }

    @Test("callTool round-trip returns echoed text")
    func callToolRoundTrip() async throws {
        guard let echoURL = TestPaths.echoMCP() else {
            Issue.record("echo-mcp executable not found. \(TestPaths.echoMCPDiagnostic())")
            return
        }
        let telemetry = CollectingMCPTelemetry()
        let supervisor = MCPStdioSupervisor(
            config: defaultConfig(name: "echo", executableURL: echoURL),
            telemetry: telemetry
        )
        try await supervisor.start()
        let result = try await supervisor.callTool(
            "echo",
            arguments: ["message": .string("hello")]
        )
        #expect(result.isError == false)
        #expect(result.textContent.contains("hello"))
        #expect(result.latencyMS >= 0)
        await supervisor.stop()
    }

    @Test("handshake timeout fails fast against a silent subprocess")
    func handshakeTimeoutFailsFast() async throws {
        let telemetry = CollectingMCPTelemetry()
        let supervisor = MCPStdioSupervisor(
            config: MCPServerConfig(
                name: "blackhole",
                executableURL: URL(fileURLWithPath: "/bin/sleep"),
                arguments: ["30"],
                environment: MCPDefaultConfigs.enrichedEnvironment(),
                handshakeTimeout: 0.2,
                callTimeout: 1,
                maxRestarts: 0,
                restartWindow: 60
            ),
            telemetry: telemetry
        )

        let started = Date()
        do {
            try await supervisor.start()
            Issue.record("expected handshake timeout")
        } catch MCPSupervisorError.handshakeTimeout {
        } catch {
            Issue.record("expected MCPSupervisorError.handshakeTimeout, got \(error)")
        }

        #expect(Date().timeIntervalSince(started) < 3)
        let state = await supervisor.state
        if case .failed(let reason) = state {
            #expect(reason.contains("handshake_timeout"))
        } else {
            Issue.record("expected failed state after handshake timeout, got \(state)")
        }
        #expect(telemetry.hasLifecycle(server: "blackhole") { event in
            if case .failed(let reason) = event {
                return reason.contains("handshake_timeout")
            }
            return false
        })
        await supervisor.stop(graceful: false)
    }

    @Test("callTool rejects tools outside the allowlist at the call boundary")
    func callToolEnforcesAllowlist() async throws {
        guard let echoURL = TestPaths.echoMCP() else {
            Issue.record("echo-mcp executable not found. \(TestPaths.echoMCPDiagnostic())")
            return
        }
        let telemetry = CollectingMCPTelemetry()
        let config = MCPServerConfig(
            name: "echo",
            executableURL: echoURL,
            arguments: [],
            environment: MCPDefaultConfigs.enrichedEnvironment(),
            allowedTools: ["something-else"],
            handshakeTimeout: 5,
            callTimeout: 5,
            maxRestarts: 0,
            restartWindow: 60
        )
        let supervisor = MCPStdioSupervisor(config: config, telemetry: telemetry)
        try await supervisor.start()
        do {
            _ = try await supervisor.callTool("echo", arguments: ["message": .string("hi")])
            Issue.record("expected toolNotAllowed")
        } catch MCPSupervisorError.toolNotAllowed(let name) {
            #expect(name == "echo")
        } catch {
            Issue.record("expected MCPSupervisorError.toolNotAllowed, got \(error)")
        }
        await supervisor.stop()
    }

    @Test("launch_failed for missing executable")
    func launchFailsForMissingExecutable() async throws {
        let telemetry = CollectingMCPTelemetry()
        let config = defaultConfig(
            name: "ghost",
            executableURL: URL(fileURLWithPath: "/tmp/definitely-not-an-executable-xyz-99999")
        )
        let supervisor = MCPStdioSupervisor(config: config, telemetry: telemetry)
        do {
            try await supervisor.start()
            Issue.record("expected launch to fail")
        } catch MCPSupervisorError.launchFailed {
        } catch {
            Issue.record("expected MCPSupervisorError.launchFailed, got \(error)")
        }
    }

    @Test("discovery times out after a successful handshake with a silent tools/list")
    func discoveryTimeout() async throws {
        let echoURL = try #require(TestPaths.echoMCP())
        let config = MCPServerConfig(
            name: "silent-list", executableURL: echoURL, arguments: ["--silent-list"], environment: [:],
            handshakeTimeout: 1, maxRestarts: 0
        )
        let supervisor = MCPStdioSupervisor(config: config, telemetry: NoopMCPTelemetry())
        let started = Date()
        await #expect(throws: MCPSupervisorError.handshakeTimeout) {
            try await supervisor.start()
        }
        #expect(Date().timeIntervalSince(started) < 6)
        #expect(await supervisor.tools.isEmpty)
        #expect(await supervisor.state == .failed("tools_list_failed: handshake_timeout"))
        await supervisor.stop(graceful: false)
    }

    @Test("discovery rejects duplicate cursors and caps the number of pages and tools")
    func boundedDiscovery() async throws {
        let config = defaultConfig(name: "docs", executableURL: URL(fileURLWithPath: "/dev/null"))
        await #expect(throws: MCPSupervisorError.transport("duplicate_cursor")) {
            try await MCPToolDiscovery.collect(config: config) { _ in ([], "again") }
        }
        await #expect(throws: MCPSupervisorError.transport("page_limit")) {
            try await MCPToolDiscovery.collect(config: config) { cursor in ([], (cursor ?? "") + "x") }
        }
        let tool = Tool(name: "read_file", description: nil, inputSchema: .object([:]))
        await #expect(throws: MCPSupervisorError.transport("tool_limit")) {
            try await MCPToolDiscovery.collect(config: config) { _ in (Array(repeating: tool, count: 513), nil) }
        }
        await #expect(throws: MCPSupervisorError.transport("duplicate_tool")) {
            try await MCPToolDiscovery.collect(config: config) { _ in ([tool, tool], nil) }
        }
    }
}
