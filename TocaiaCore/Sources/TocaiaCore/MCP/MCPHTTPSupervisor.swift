import Foundation
import MCP

public actor MCPHTTPSupervisor: MCPSupervising {
    public nonisolated let config: MCPServerConfig
    public private(set) var state: MCPSupervisorState = .idle
    public private(set) var tools: [MCPToolDescriptor] = []
    public private(set) var lastError: String?

    private let httpConfig: MCPHTTPTransportConfig
    private let telemetry: any MCPTelemetry
    private let configStore: ConfigFileStore?
    private let oauthURLOpener: (@Sendable (URL) -> Void)?

    private var client: MCP.Client?

    public init(
        config: MCPServerConfig,
        httpConfig: MCPHTTPTransportConfig,
        telemetry: any MCPTelemetry,
        oauthURLOpener: (@Sendable (URL) -> Void)? = nil,
        configStore: ConfigFileStore? = nil
    ) {
        self.config = config
        self.httpConfig = httpConfig
        self.telemetry = telemetry
        self.oauthURLOpener = oauthURLOpener
        self.configStore = configStore
    }

    public func start() async throws {
        switch state {
        case .ready, .starting:
            return
        case .idle, .failed, .stopped:
            break
        }

        state = .starting
        tools = []
        lastError = nil

        let requestModifier = Self.makeRequestModifier(
            headers: httpConfig.headers,
            auth: httpConfig.auth
        )

        let authorizer: (any HTTPClientAuthorizer)?
        do {
            guard httpConfig.isValidEndpoint else {
                throw MCPSupervisorError.httpAuthFailed("insecure_endpoint")
            }
            authorizer = try makeAuthorizer(for: httpConfig.auth)
        } catch {
            let reason = "\(error)"
            state = .failed("http_auth_failed: \(reason)")
            lastError = reason
            telemetry.recordLifecycle(server: config.name, event: .failed("http_auth_failed: \(reason)"))
            throw error
        }

        let transport = HTTPClientTransport(
            endpoint: httpConfig.url,
            authorizer: authorizer,
            requestModifier: requestModifier
        )
        let mcpClient = MCP.Client(name: "Tocaia", version: bundleShortVersion())
        self.client = mcpClient

        do {
            _ = try await withTimeout(
                seconds: config.handshakeTimeout,
                onTimeout: { MCPSupervisorError.handshakeTimeout },
                onTimeoutCleanup: { [mcpClient] in
                    await mcpClient.disconnect()
                }
            ) {
                try await mcpClient.connect(transport: transport)
            }
        } catch {
            await mcpClient.disconnect()
            guard client === mcpClient else { throw CancellationError() }
            client = nil
            let reason = error is MCPSupervisorError ? "handshake_timeout" : "connect_failed"
            state = .failed("handshake_failed: \(reason)")
            lastError = reason
            telemetry.recordLifecycle(server: config.name, event: .failed("handshake_failed: \(reason)"))
            throw error
        }

        guard client === mcpClient else { throw CancellationError() }
        do {
            try await refreshTools()
        } catch {
            let reason = (error as? MCPSupervisorError)?.description ?? "discovery_failed"
            await mcpClient.disconnect()
            guard client === mcpClient else { throw CancellationError() }
            self.client = nil
            state = .failed("tools_list_failed: \(reason)")
            lastError = reason
            telemetry.recordLifecycle(server: config.name, event: .failed("tools_list_failed: \(reason)"))
            throw error
        }

        guard client === mcpClient else { throw CancellationError() }
        state = .ready
        telemetry.recordLifecycle(server: config.name, event: .ready(toolCount: tools.count))
    }

    public func stop(graceful: Bool = true) async {
        let priorState = state
        state = .stopped
        tools = []
        let oldClient = client
        client = nil
        await oldClient?.disconnect()
        if priorState != .stopped {
            telemetry.recordLifecycle(server: config.name, event: .stopped)
        }
    }

    public func callTool(_ name: String, arguments: [String: MCP.Value]?) async throws -> MCPToolResult {
        try await performToolCall(name, arguments: arguments, client: client, telemetry: telemetry)
    }

    public func refreshTools() async throws {
        guard let client else { return }
        let discovered = try await discoverTools(client: client)
        guard self.client === client else { throw CancellationError() }
        tools = discovered
    }

    func makeAuthorizer(for auth: MCPHTTPAuthConfig) throws -> (any HTTPClientAuthorizer)? {
        switch auth {
        case .none, .bearer:
            return nil
        case .oauth(let oauthCfg):
            let delegate: any OAuthAuthorizationDelegate
            let redirectURI: URL?
            if let opener = oauthURLOpener {
                guard let port = try? LoopbackCallbackServer.reservePort() else {
                    throw MCPSupervisorError.httpAuthFailed("port_unavailable")
                }
                let interactive = TocaiaOAuthDelegate(reservedPort: port, openURL: opener)
                delegate = interactive
                redirectURI = interactive.redirectURI
            } else {
                guard oauthCfg.tokenBundle != nil else {
                    throw MCPSupervisorError.httpAuthFailed("no_oauth_delegate")
                }
                delegate = PassiveOAuthDelegate()
                redirectURI = nil
            }
            let configuration = OAuthConfiguration(
                grantType: .authorizationCode,
                authentication: Self.authentication(for: oauthCfg),
                endpointOverrides: .init(authorizationServerURL: oauthCfg.tokenBundle?.authorizationServer),
                authorizationRedirectURI: redirectURI,
                clientName: oauthCfg.clientName ?? "Tocaia",
                authorizationDelegate: delegate
            )
            let storage = ConfigFileTokenStorage(
                serverName: config.name, store: configStore ?? .shared,
                expectedServer: httpConfig, refreshing: true
            )
            return OAuthAuthorizer(configuration: configuration, tokenStorage: storage)
        }
    }

    static func authentication(for oauthCfg: MCPOAuthConfig) -> OAuthConfiguration.TokenEndpointAuthentication {
        if let cid = oauthCfg.clientID, !cid.isEmpty,
           let secret = oauthCfg.clientSecret, !secret.isEmpty
        {
            return .clientSecretBasic(clientID: cid, clientSecret: secret)
        }
        return .none(clientID: oauthCfg.clientID ?? "")
    }

    static func makeRequestModifier(
        headers: [String: String],
        auth: MCPHTTPAuthConfig
    ) -> @Sendable (URLRequest) -> URLRequest {
        let bearer: String?
        if case .bearer(let token) = auth {
            bearer = token
        } else {
            bearer = nil
        }
        let staticHeaders = headers
        return { request in
            var modified = request
            for (key, value) in staticHeaders {
                modified.setValue(value, forHTTPHeaderField: key)
            }
            if let bearer {
                modified.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
            }
            return modified
        }
    }

    private func bundleShortVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
}

private struct PassiveOAuthDelegate: OAuthAuthorizationDelegate {
    func presentAuthorizationURL(_ url: URL) async throws -> URL {
        throw MCPSupervisorError.httpAuthFailed("authorization_required")
    }
}
