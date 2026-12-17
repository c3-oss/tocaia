import Foundation
import Testing
import MCP
@testable import TocaiaCore

@Suite("ConfigFileTokenStorage")
struct ConfigFileTokenStorageTests {
    private static func makeTempURL() -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("tocaia-token-storage-\(UUID().uuidString)", isDirectory: true)
        return base.appendingPathComponent("config.json")
    }

    private static func cleanup(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private static func seedHTTPOAuthServer(_ store: ConfigFileStore, name: String) throws {
        let server = MCPServerConfig(
            name: name,
            transport: .http(MCPHTTPTransportConfig(
                url: URL(string: "https://mcp.example.com/")!,
                headers: [:],
                auth: .oauth(MCPOAuthConfig(scopes: ["read"], clientName: "Tocaia"))
            ))
        )
        try store.update { config in
            config.mcp.customServers.append(server)
        }
    }

    @Test("save stores token bundle inline under the named server")
    func saveStoresBundle() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        try Self.seedHTTPOAuthServer(store, name: "linear")

        let storage = ConfigFileTokenStorage(serverName: "linear", store: store)
        let token = OAuthAccessToken(
            value: "ato-1",
            tokenType: "Bearer",
            expiresAt: Date(timeIntervalSince1970: 1_700_000_000),
            scopes: ["read", "write"],
            authorizationServer: URL(string: "https://as.example.com"),
            refreshToken: "rt-1",
            clientID: "dcr-cid"
        )
        storage.save(token)

        let server = store.current.mcp.customServers.first { $0.name == "linear" }
        let http = try #require(server?.httpTransport)
        guard case .oauth(let oauth) = http.auth else {
            Issue.record("expected .oauth auth")
            return
        }
        let bundle = try #require(oauth.tokenBundle)
        #expect(bundle.accessToken == "ato-1")
        #expect(bundle.refreshToken == "rt-1")
        #expect(bundle.clientID == "dcr-cid")
        #expect(Set(bundle.scopes) == Set(["read", "write"]))
        #expect(oauth.clientID == "dcr-cid")
    }

    @Test("load returns the persisted token round-trip")
    func loadRoundTrips() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        try Self.seedHTTPOAuthServer(store, name: "linear")

        let storage = ConfigFileTokenStorage(serverName: "linear", store: store)
        let token = OAuthAccessToken(
            value: "ato-2",
            tokenType: "Bearer",
            expiresAt: nil,
            scopes: ["read"],
            authorizationServer: URL(string: "https://as.example.com"),
            refreshToken: "rt-2",
            clientID: nil
        )
        storage.save(token)

        let loaded = try #require(storage.load())
        #expect(loaded.value == "ato-2")
        #expect(loaded.refreshToken == "rt-2")
        #expect(loaded.scopes == ["read"])
    }

    @Test("load returns nil for a non-OAuth server")
    func loadReturnsNilForBearerServer() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        let bearerServer = MCPServerConfig(
            name: "github",
            transport: .http(MCPHTTPTransportConfig(
                url: URL(string: "https://api.github.com/mcp/")!,
                auth: .bearer(token: "ghp_x")
            ))
        )
        try store.update { config in config.mcp.customServers.append(bearerServer) }

        let storage = ConfigFileTokenStorage(serverName: "github", store: store)
        #expect(storage.load() == nil)
    }

    @Test("clear removes the bundle while preserving the server")
    func clearRemovesBundle() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        try Self.seedHTTPOAuthServer(store, name: "linear")

        let storage = ConfigFileTokenStorage(serverName: "linear", store: store)
        storage.save(OAuthAccessToken(
            value: "ato-3",
            tokenType: "Bearer",
            expiresAt: nil,
            scopes: [],
            authorizationServer: nil,
            refreshToken: nil,
            clientID: nil
        ))
        #expect(storage.load() != nil)

        storage.clear()
        #expect(storage.load() == nil)
        let server = store.current.mcp.customServers.first { $0.name == "linear" }
        #expect(server != nil, "clear must not remove the server itself")
    }

    @Test("save is a no-op when the server is missing")
    func saveIsNoopForMissingServer() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        let storage = ConfigFileTokenStorage(serverName: "ghost", store: store)
        storage.save(OAuthAccessToken(
            value: "ato",
            tokenType: "Bearer",
            expiresAt: nil,
            scopes: [],
            authorizationServer: nil,
            refreshToken: nil,
            clientID: nil
        ))
        #expect(store.current.mcp.customServers.isEmpty)
    }

    @Test("a replaced server cannot read, overwrite or clear tokens from another authorization")
    func replacementInvalidatesStorage() throws {
        let store = ConfigFileStore.inMemory()
        try Self.seedHTTPOAuthServer(store, name: "work")
        let original = ConfigFileTokenStorage(serverName: "work", store: store)
        let http = MCPHTTPTransportConfig(
            url: URL(string: "https://another.example.com/")!,
            auth: .oauth(MCPOAuthConfig(tokenBundle: .init(accessToken: "new")))
        )
        try store.update { $0.mcp.customServers = [.init(name: "work", transport: .http(http))] }
        let token = OAuthAccessToken(
            value: "stale", tokenType: "Bearer", expiresAt: nil, scopes: [],
            authorizationServer: nil, refreshToken: nil, clientID: nil
        )
        #expect(original.load() == nil)
        #expect(throws: MCPAuthorizer.Failure.self) { try original.persist(token) }
        original.clear()
        #expect(ConfigFileTokenStorage(serverName: "work", store: store).load()?.value == "new")
    }

    @Test("SDK cache invalidation keeps the refresh credential across failed and successful retries")
    func refreshPreservesCredentials() throws {
        let store = ConfigFileStore.inMemory()
        try Self.seedHTTPOAuthServer(store, name: "work")
        let sdk = ConfigFileTokenStorage(serverName: "work", store: store, refreshing: true)
        let issuer = URL(string: "https://auth.example.com")!
        func token(_ value: String, refresh: String? = nil) -> OAuthAccessToken {
            OAuthAccessToken(
                value: value, tokenType: "Bearer", expiresAt: nil, scopes: [],
                authorizationServer: value == "initial" ? issuer : nil,
                refreshToken: refresh, clientID: value == "initial" ? "configured" : nil
            )
        }
        try sdk.persist(token("initial", refresh: "original"))
        sdk.clear()
        #expect(sdk.load()?.isExpired() == true)
        #expect(sdk.load()?.refreshToken == "original")
        sdk.clear()
        sdk.save(token("new"))
        #expect(sdk.load()?.value == "new")
        #expect(sdk.load()?.refreshToken == "original")
        #expect(sdk.load()?.authorizationServer == issuer)
        #expect(sdk.load()?.clientID == "configured")
        sdk.clear()
        sdk.save(token("rotated", refresh: "replacement"))
        #expect(sdk.load()?.refreshToken == "replacement")
        ConfigFileTokenStorage.clearTokens(forServer: "work", store: store)
        #expect(sdk.load() == nil)
        #expect(throws: MCPAuthorizer.Failure.self) { try sdk.persist(token("stale")) }
        #expect(ConfigFileTokenStorage(serverName: "work", store: store).load() == nil)
    }

    @Test("a rejected token without refresh cannot produce an authorization header")
    func rejectedAccessOnlyToken() throws {
        let store = ConfigFileStore.inMemory()
        try Self.seedHTTPOAuthServer(store, name: "work")
        let storage = ConfigFileTokenStorage(serverName: "work", store: store, refreshing: true)
        try storage.persist(OAuthAccessToken(
            value: "rejected", tokenType: "Bearer", expiresAt: nil, scopes: [],
            authorizationServer: nil, refreshToken: nil
        ))
        storage.clear()
        #expect(storage.load() == nil)
    }

    @Test("the same OAuth authorizer retries after a transient refresh failure without reusing rejected access")
    func authorizerRetriesRefresh() async throws {
        let store = ConfigFileStore.inMemory()
        try Self.seedHTTPOAuthServer(store, name: "work")
        let storage = ConfigFileTokenStorage(serverName: "work", store: store, refreshing: true)
        let endpoint = URL(string: "https://mcp.example.com/")!
        try storage.persist(OAuthAccessToken(
            value: "rejected", tokenType: "Bearer", expiresAt: nil, scopes: [],
            authorizationServer: URL(string: "https://auth.example.com")!,
            refreshToken: "renew", clientID: "test"
        ))
        let authorizer = OAuthAuthorizer(
            configuration: .init(grantType: .authorizationCode, authentication: .none(clientID: "test")),
            tokenStorage: storage
        )
        func challenge(_ transport: URLProtocol.Type) async throws -> Bool {
            let config = URLSessionConfiguration.ephemeral
            config.protocolClasses = [transport]
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            return try await authorizer.handleChallenge(
                statusCode: 401, headers: ["WWW-Authenticate": "Bearer"], endpoint: endpoint, session: session
            )
        }

        #expect(authorizer.authorizationHeader(for: endpoint) == "Bearer rejected")
        do {
            _ = try await challenge(UnavailableTokenEndpoint.self)
            Issue.record("Expected a transient refresh failure")
        } catch OAuthAuthorizationError.tokenRequestFailed(let code, _) {
            #expect(code == 503)
        }
        #expect(authorizer.authorizationHeader(for: endpoint) == nil)
        #expect(storage.load()?.refreshToken == "renew")
        let refreshed = try await challenge(OAuthRefreshTransport.self)
        #expect(refreshed)
        #expect(authorizer.authorizationHeader(for: endpoint) == "Bearer fresh")
        ConfigFileTokenStorage.clearTokens(forServer: "work", store: store)
        #expect(authorizer.authorizationHeader(for: endpoint) == nil)
    }
}

private class OAuthRefreshTransport: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    var tokenStatus: Int { 200 }

    override func startLoading() {
        guard let url = request.url else { return }
        let body: String
        if url.path == "/token" {
            body = #"{"access_token":"fresh","token_type":"Bearer"}"#
        } else if url.host == "mcp.example.com" {
            body = #"{"authorization_servers":["https://auth.example.com"]}"#
        } else {
            body = #"{"issuer":"https://auth.example.com","token_endpoint":"https://auth.example.com/token"}"#
        }
        let response = HTTPURLResponse(
            url: url, statusCode: url.path == "/token" ? tokenStatus : 200, httpVersion: nil, headerFields: nil
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class UnavailableTokenEndpoint: OAuthRefreshTransport, @unchecked Sendable {
    override var tokenStatus: Int { 503 }
}
