import Foundation
import Testing
import MCP
@testable import TocaiaCore

@Suite("MCPHTTPSupervisor")
struct MCPHTTPSupervisorTests {
    @Test("requestModifier injects custom headers and bearer token")
    func requestModifierMergesHeadersAndBearer() {
        let modifier = MCPHTTPSupervisor.makeRequestModifier(
            headers: ["X-Custom": "abc", "X-Trace": "xyz"],
            auth: .bearer(token: "secret-token")
        )
        let request = URLRequest(url: URL(string: "https://mcp.example.com/")!)
        let result = modifier(request)
        #expect(result.value(forHTTPHeaderField: "X-Custom") == "abc")
        #expect(result.value(forHTTPHeaderField: "X-Trace") == "xyz")
        #expect(result.value(forHTTPHeaderField: "Authorization") == "Bearer secret-token")
    }

    @Test("requestModifier without bearer leaves Authorization untouched")
    func requestModifierWithoutBearer() {
        let modifier = MCPHTTPSupervisor.makeRequestModifier(
            headers: ["X-Custom": "abc"],
            auth: .none
        )
        var request = URLRequest(url: URL(string: "https://mcp.example.com/")!)
        request.setValue("preserved", forHTTPHeaderField: "Authorization")
        let result = modifier(request)
        #expect(result.value(forHTTPHeaderField: "Authorization") == "preserved")
        #expect(result.value(forHTTPHeaderField: "X-Custom") == "abc")
    }

    @Test("requestModifier bearer overrides Authorization set on the request")
    func requestModifierBearerOverrides() {
        let modifier = MCPHTTPSupervisor.makeRequestModifier(
            headers: [:],
            auth: .bearer(token: "from-config")
        )
        var request = URLRequest(url: URL(string: "https://mcp.example.com/")!)
        request.setValue("Bearer stale", forHTTPHeaderField: "Authorization")
        let result = modifier(request)
        #expect(result.value(forHTTPHeaderField: "Authorization") == "Bearer from-config")
    }

    @Test("start with OAuth auth and no URL opener fails with no_oauth_delegate")
    func startFailsWithoutOAuthDelegate() async throws {
        let telemetry = CollectingMCPTelemetry()
        let config = MCPServerConfig(
            name: "needs-oauth",
            transport: .http(MCPHTTPTransportConfig(
                url: URL(string: "https://mcp.example.com/")!,
                auth: .oauth(MCPOAuthConfig())
            )),
            handshakeTimeout: 2,
            callTimeout: 2,
            maxRestarts: 0,
            restartWindow: 60
        )
        let supervisor = MCPHTTPSupervisor(
            config: config,
            httpConfig: config.httpTransport!,
            telemetry: telemetry,
            oauthURLOpener: nil
        )
        do {
            try await supervisor.start()
            Issue.record("expected httpAuthFailed")
        } catch MCPSupervisorError.httpAuthFailed(let reason) {
            #expect(reason == "no_oauth_delegate")
        } catch {
            Issue.record("expected MCPSupervisorError.httpAuthFailed, got \(error)")
        }
        #expect(telemetry.hasLifecycle(server: "needs-oauth") { event in
            if case .failed(let reason) = event {
                return reason.contains("no_oauth_delegate")
            }
            return false
        })
    }

    @Test("callTool on a non-ready HTTP supervisor throws serverNotReady")
    func callToolOnIdleSupervisor() async throws {
        let telemetry = CollectingMCPTelemetry()
        let config = MCPServerConfig(
            name: "idle",
            transport: .http(MCPHTTPTransportConfig(
                url: URL(string: "https://mcp.example.com/")!,
                auth: .none
            ))
        )
        let supervisor = MCPHTTPSupervisor(
            config: config,
            httpConfig: config.httpTransport!,
            telemetry: telemetry
        )
        do {
            _ = try await supervisor.callTool("any", arguments: nil)
            Issue.record("expected serverNotReady")
        } catch MCPSupervisorError.serverNotReady {
        } catch {
            Issue.record("expected MCPSupervisorError.serverNotReady, got \(error)")
        }
    }

    @Test("a saved OAuth token authenticates without an interactive URL opener")
    func oauthTokenBootsSilently() async throws {
        let store = ConfigFileStore.inMemory()
        let http = MCPHTTPTransportConfig(
            url: URL(string: "https://example.test/mcp")!,
            auth: .oauth(MCPOAuthConfig(tokenBundle: .init(accessToken: "cached")))
        )
        let config = MCPServerConfig(name: "saved", transport: .http(http))
        try store.update { $0.mcp.customServers = [config] }
        let supervisor = MCPHTTPSupervisor(
            config: config, httpConfig: http, telemetry: NoopMCPTelemetry(), configStore: store
        )
        let authorizer = try await supervisor.makeAuthorizer(for: http.auth)
        #expect(authorizer?.authorizationHeader(for: http.url) == "Bearer cached")
    }

    @Test("OAuth authorization requests only the configured scopes")
    func configuredScopes() throws {
        #expect(try MCPAuthorizer.authorizationChallenge(scopes: nil) == "Bearer")
        #expect(try MCPAuthorizer.authorizationChallenge(scopes: ["read", "profile"]) == "Bearer scope=\"profile read\"")
        for scope in ["", "bad scope", "bad\"scope", "bad\\scope", "bad\nscope"] {
            #expect(throws: MCPAuthorizer.Failure.self) {
                try MCPAuthorizer.authorizationChallenge(scopes: [scope])
            }
        }
    }

    @Test("remote credentials and headers require a secure endpoint")
    func endpointValidation() {
        let remote = URL(string: "http://mcp.example.com/")!
        let local = URL(string: "http://127.0.0.1:8080/mcp")!
        #expect(MCPHTTPTransportConfig(url: remote).isValidEndpoint)
        #expect(!MCPHTTPTransportConfig(url: remote, auth: .bearer(token: "test")).isValidEndpoint)
        #expect(!MCPHTTPTransportConfig(url: remote, headers: ["X-Test": "test"]).isValidEndpoint)
        #expect(MCPHTTPTransportConfig(url: local, auth: .bearer(token: "test")).isValidEndpoint)
        #expect(!MCPHTTPTransportConfig(url: URL(string: "https://user:secret@example.org")!).isValidEndpoint)
    }
}
