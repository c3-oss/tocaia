import Foundation
import Testing
@testable import TocaiaCore

@Suite("MCPServerConfig Codable")
struct MCPServerConfigCodableTests {
    @Test("legacy stdio JSON without 'type' decodes into stdio transport")
    func legacyStdioDecodes() throws {
        let json = """
        {
          "name": "fs",
          "executable": "/usr/local/bin/server",
          "arguments": ["--port", "1234"],
          "environment": {"FOO": "bar"},
          "allowed_tools": ["list", "read"],
          "handshake_timeout": 8,
          "call_timeout": 12,
          "max_restarts": 2,
          "restart_window": 30
        }
        """.data(using: .utf8)!

        let config = try JSONDecoder().decode(MCPServerConfig.self, from: json)
        #expect(config.name == "fs")
        #expect(config.allowedTools == ["list", "read"])
        #expect(config.handshakeTimeout == 8)
        #expect(config.callTimeout == 12)
        #expect(config.maxRestarts == 2)
        #expect(config.restartWindow == 30)

        let stdio = try #require(config.stdioTransport)
        #expect(stdio.executableURL.path == "/usr/local/bin/server")
        #expect(stdio.arguments == ["--port", "1234"])
        #expect(stdio.environment == ["FOO": "bar"])
    }

    @Test("re-encoding a legacy-decoded stdio value writes 'type: stdio'")
    func legacyStdioReencodesWithType() throws {
        let legacy = """
        {
          "name": "fs",
          "executable": "/bin/echo",
          "arguments": [],
          "environment": {}
        }
        """.data(using: .utf8)!

        let config = try JSONDecoder().decode(MCPServerConfig.self, from: legacy)
        let reencoded = try JSONEncoder().encode(config)
        let dict = try #require(
            JSONSerialization.jsonObject(with: reencoded) as? [String: Any]
        )
        #expect((dict["type"] as? String) == "stdio")
        #expect((dict["executable"] as? String) == "/bin/echo")
    }

    @Test("stdio round-trip preserves all fields")
    func stdioRoundTrip() throws {
        let original = MCPServerConfig(
            name: "ripgrep",
            transport: .stdio(MCPStdioTransportConfig(
                executableURL: URL(fileURLWithPath: "/opt/homebrew/bin/mcp-ripgrep"),
                arguments: ["--root", "/tmp"],
                environment: ["RG_ROOT": "/tmp"]
            )),
            allowedTools: ["search"],
            handshakeTimeout: 7,
            callTimeout: 14,
            maxRestarts: 1,
            restartWindow: 45
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MCPServerConfig.self, from: data)
        #expect(decoded == original)
    }

    @Test("http + bearer round-trip preserves URL, headers, and token")
    func httpBearerRoundTrip() throws {
        let original = MCPServerConfig(
            name: "github",
            transport: .http(MCPHTTPTransportConfig(
                url: URL(string: "https://api.githubcopilot.com/mcp/")!,
                headers: ["X-Trace": "abc"],
                auth: .bearer(token: "ghp_secret_token")
            ))
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MCPServerConfig.self, from: data)
        #expect(decoded == original)

        let http = try #require(decoded.httpTransport)
        #expect(http.url.absoluteString == "https://api.githubcopilot.com/mcp/")
        #expect(http.headers == ["X-Trace": "abc"])
        if case .bearer(let token) = http.auth {
            #expect(token == "ghp_secret_token")
        } else {
            Issue.record("expected .bearer auth")
        }
    }

    @Test("http + oauth round-trip preserves DCR client_id and token bundle")
    func httpOAuthRoundTrip() throws {
        let bundle = MCPOAuthTokenBundle(
            accessToken: "ato",
            tokenType: "Bearer",
            refreshToken: "rtk",
            expiresAt: Date(timeIntervalSince1970: 1_700_000_000),
            scopes: ["read", "tools"],
            authorizationServer: URL(string: "https://as.example.com")!,
            clientID: "dcr-client-id"
        )
        let oauth = MCPOAuthConfig(
            scopes: ["read"],
            clientName: "Tocaia",
            clientID: "dcr-client-id",
            clientSecret: "dcr-secret",
            clientSecretExpiresAt: Date(timeIntervalSince1970: 1_700_900_000),
            tokenBundle: bundle
        )
        let original = MCPServerConfig(
            name: "linear",
            transport: .http(MCPHTTPTransportConfig(
                url: URL(string: "https://mcp.linear.app/mcp")!,
                headers: [:],
                auth: .oauth(oauth)
            ))
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(MCPServerConfig.self, from: data)
        #expect(decoded == original)
    }

    @Test("http with no headers and no auth decodes with defaults")
    func httpMinimalDecodes() throws {
        let json = """
        {
          "name": "open",
          "type": "http",
          "http": { "url": "https://mcp.example.com/" }
        }
        """.data(using: .utf8)!

        let config = try JSONDecoder().decode(MCPServerConfig.self, from: json)
        let http = try #require(config.httpTransport)
        #expect(http.headers.isEmpty)
        if case .none = http.auth {
        } else {
            Issue.record("expected .none auth")
        }
    }

    @Test("explicit type=stdio decodes the same as legacy flat shape")
    func explicitStdioTypeDecodes() throws {
        let json = """
        {
          "name": "fs",
          "type": "stdio",
          "executable": "/bin/cat",
          "arguments": [],
          "environment": {}
        }
        """.data(using: .utf8)!

        let config = try JSONDecoder().decode(MCPServerConfig.self, from: json)
        let stdio = try #require(config.stdioTransport)
        #expect(stdio.executableURL.path == "/bin/cat")
    }

    @Test("stdio config missing 'executable' fails to decode")
    func stdioWithoutExecutableFailsToDecode() {
        let json = """
        {
          "name": "broken",
          "type": "stdio"
        }
        """.data(using: .utf8)!

        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(MCPServerConfig.self, from: json)
        }
    }

    @Test("unknown transport type fails to decode")
    func unknownTransportFailsToDecode() {
        let json = """
        {
          "name": "broken",
          "type": "wormhole",
          "executable": "/bin/cat"
        }
        """.data(using: .utf8)!

        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(MCPServerConfig.self, from: json)
        }
    }
}
