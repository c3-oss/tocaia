import Foundation
import MCP
import os

public final class ConfigFileTokenStorage: TokenStorage, @unchecked Sendable {
    private let serverName: String
    private let store: ConfigFileStore

    private struct State: Sendable {
        var server: MCPHTTPTransportConfig?
        var accessRejected = false
    }

    private let state: OSAllocatedUnfairLock<State>
    private let refreshing: Bool
    private let log = Logger(subsystem: "app.tocaia.Tocaia", category: "mcp.oauth")

    init(
        serverName: String,
        store: ConfigFileStore = .shared,
        expectedServer: MCPHTTPTransportConfig? = nil,
        refreshing: Bool = false
    ) {
        self.serverName = serverName
        self.store = store
        self.refreshing = refreshing
        let http = expectedServer ?? store.current.mcp.customServers.first { $0.name == serverName }?.httpTransport
        self.state = OSAllocatedUnfairLock(initialState: State(server: http))
    }

    public static func clearTokens(forServer name: String, store: ConfigFileStore = .shared) {
        ConfigFileTokenStorage(serverName: name, store: store).clear()
    }

    public func save(_ token: OAuthAccessToken) {
        do { try persist(token) } catch { log.error("Failed to persist OAuth token") }
    }

    func persist(_ token: OAuthAccessToken) throws {
        try replace(token)
    }

    public func load() -> OAuthAccessToken? {
        state.withLock { current in
            guard let http = current.server,
                  store.current.mcp.customServers.first(where: { $0.name == serverName })?.httpTransport == http,
                  case .oauth(let oauth) = http.auth, let bundle = oauth.tokenBundle else { return nil }
            if current.accessRejected, bundle.refreshToken?.isEmpty != false { return nil }
            return OAuthAccessToken(
                value: current.accessRejected ? "" : bundle.accessToken,
                tokenType: bundle.tokenType,
                expiresAt: current.accessRejected ? .distantPast : bundle.expiresAt,
                scopes: Set(bundle.scopes),
                authorizationServer: bundle.authorizationServer,
                refreshToken: bundle.refreshToken,
                clientID: bundle.clientID
            )
        }
    }

    public func clear() {
        // The SDK clears before discovery, then reads the refresh token again on retry.
        if refreshing {
            state.withLock { $0.accessRejected = true }
            return
        }
        do { try replace(nil) } catch { log.error("Failed to clear OAuth token") }
    }

    private func replace(_ token: OAuthAccessToken?) throws {
        try state.withLock { current in
            var next: MCPHTTPTransportConfig?
            try store.update { config in
                guard let index = config.mcp.customServers.firstIndex(where: { $0.name == serverName }),
                      config.mcp.customServers[index].httpTransport == current.server,
                      let http = current.server, case .oauth(let oauth) = http.auth else {
                    throw MCPAuthorizer.Failure.oauth("server_changed")
                }
                let bundle = try token.map { try tokenBundle($0, previous: refreshing ? oauth.tokenBundle : nil) }
                let updated = Self.replacingOAuthState(
                    in: config.mcp.customServers[index], http: http, oauth: oauth, bundle: bundle
                )
                config.mcp.customServers[index] = updated
                next = updated.httpTransport
            }
            current = State(server: next)
        }
    }

    private func tokenBundle(
        _ token: OAuthAccessToken, previous: MCPOAuthTokenBundle?
    ) throws -> MCPOAuthTokenBundle {
        if let issuer = previous?.authorizationServer, let next = token.authorizationServer, issuer != next {
            throw MCPAuthorizer.Failure.oauth("issuer_changed")
        }
        if let client = previous?.clientID, let next = token.clientID, client != next {
            throw MCPAuthorizer.Failure.oauth("client_changed")
        }
        return MCPOAuthTokenBundle(
            accessToken: token.value,
            tokenType: token.tokenType,
            refreshToken: token.refreshToken ?? previous?.refreshToken,
            expiresAt: token.expiresAt,
            scopes: token.scopes.sorted(),
            authorizationServer: token.authorizationServer ?? previous?.authorizationServer,
            clientID: token.clientID ?? previous?.clientID
        )
    }

    private static func replacingOAuthState(
        in server: MCPServerConfig,
        http: MCPHTTPTransportConfig,
        oauth: MCPOAuthConfig,
        bundle: MCPOAuthTokenBundle?
    ) -> MCPServerConfig {
        let clientID = bundle?.clientID ?? oauth.clientID
        let nextOAuth = MCPOAuthConfig(
            scopes: oauth.scopes,
            clientName: oauth.clientName,
            clientID: clientID,
            clientSecret: oauth.clientSecret,
            clientSecretExpiresAt: oauth.clientSecretExpiresAt,
            tokenBundle: bundle
        )
        let nextHTTP = MCPHTTPTransportConfig(
            url: http.url,
            headers: http.headers,
            auth: .oauth(nextOAuth)
        )
        return MCPServerConfig(
            name: server.name,
            transport: .http(nextHTTP),
            allowedTools: server.allowedTools,
            handshakeTimeout: server.handshakeTimeout,
            callTimeout: server.callTimeout,
            maxRestarts: server.maxRestarts,
            restartWindow: server.restartWindow
        )
    }
}
