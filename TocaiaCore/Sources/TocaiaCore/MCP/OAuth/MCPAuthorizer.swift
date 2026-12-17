import Foundation
import MCP

/// Explicit OAuth authorization from server settings.
public enum MCPAuthorizer {
    public enum Failure: Error, Sendable, CustomStringConvertible {
        case serverNotFound(String)
        case notOAuthConfigured(String)
        case oauth(String)

        public var description: String {
            switch self {
            case .serverNotFound(let name):     return "server_not_found: \(name)"
            case .notOAuthConfigured(let name): return "not_oauth_configured: \(name)"
            case .oauth(let msg):               return "oauth_failed: \(msg)"
            }
        }
    }

    public static func runAuthorizationFlow(
        for serverName: String,
        openURL: @escaping @Sendable (URL) -> Void,
        store: ConfigFileStore = .shared
    ) async throws {
        guard let server = store.current.mcp.customServers.first(where: { $0.name == serverName }) else {
            throw Failure.serverNotFound(serverName)
        }
        guard case .http(let http) = server.transport,
              case .oauth(let oauthCfg) = http.auth
        else {
            throw Failure.notOAuthConfigured(serverName)
        }

        guard http.isValidEndpoint else { throw Failure.oauth("insecure_endpoint") }
        let challenge = try authorizationChallenge(scopes: oauthCfg.scopes)
        let port = try LoopbackCallbackServer.reservePort()
        let delegate = TocaiaOAuthDelegate(reservedPort: port, openURL: openURL)
        let configuration = OAuthConfiguration(
            grantType: .authorizationCode,
            authentication: MCPHTTPSupervisor.authentication(for: oauthCfg),
            authorizationRedirectURI: delegate.redirectURI,
            clientName: oauthCfg.clientName ?? "Tocaia",
            authorizationDelegate: delegate
        )
        let staged = InMemoryTokenStorage()
        let authorizer = OAuthAuthorizer(configuration: configuration, tokenStorage: staged)

        do {
            let authorized = try await authorizer.handleChallenge(
                statusCode: 401,
                headers: ["WWW-Authenticate": challenge],
                endpoint: http.url,
                operationKey: "tocaia.authorize.\(serverName)",
                session: URLSession.shared
            )
            guard authorized, let token = staged.load() else { throw Failure.oauth("missing_token") }
            try Task.checkCancellation()
            try ConfigFileTokenStorage(
                serverName: serverName, store: store, expectedServer: http
            ).persist(token)
        } catch let error as Failure {
            throw error
        } catch {
            throw Failure.oauth("authorization_failed")
        }
    }

    static func authorizationChallenge(scopes: Set<String>?) throws -> String {
        guard let scopes, !scopes.isEmpty else { return "Bearer" }
        for scope in scopes {
            guard !scope.isEmpty, scope.utf8.allSatisfy({
                $0 == 0x21 || (0x23...0x5B).contains($0) || (0x5D...0x7E).contains($0)
            }) else { throw Failure.oauth("invalid_scope") }
        }
        return "Bearer scope=\"\(scopes.sorted().joined(separator: " "))\""
    }
}
