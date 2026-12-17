import Foundation

public struct MCPStdioTransportConfig: Sendable, Hashable, Codable {
    public let executableURL: URL
    public let arguments: [String]
    public let environment: [String: String]

    public init(
        executableURL: URL,
        arguments: [String] = [],
        environment: [String: String] = [:]
    ) {
        self.executableURL = executableURL
        self.arguments = arguments
        self.environment = environment
    }

    enum CodingKeys: String, CodingKey {
        case executableURL = "executable"
        case arguments
        case environment
    }
}

public struct MCPOAuthTokenBundle: Sendable, Hashable, Codable {
    public let accessToken: String
    public let tokenType: String
    public let refreshToken: String?
    public let expiresAt: Date?
    public let scopes: [String]
    public let authorizationServer: URL?
    public let clientID: String?

    public init(
        accessToken: String,
        tokenType: String = "Bearer",
        refreshToken: String? = nil,
        expiresAt: Date? = nil,
        scopes: [String] = [],
        authorizationServer: URL? = nil,
        clientID: String? = nil
    ) {
        self.accessToken = accessToken
        self.tokenType = tokenType
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.scopes = scopes
        self.authorizationServer = authorizationServer
        self.clientID = clientID
    }

    enum CodingKeys: String, CodingKey {
        case accessToken         = "access_token"
        case tokenType           = "token_type"
        case refreshToken        = "refresh_token"
        case expiresAt           = "expires_at"
        case scopes
        case authorizationServer = "authorization_server"
        case clientID            = "client_id"
    }
}

public struct MCPOAuthConfig: Sendable, Hashable, Codable {
    public let scopes: Set<String>?
    public let clientName: String?
    public let clientID: String?
    public let clientSecret: String?
    public let clientSecretExpiresAt: Date?
    public let tokenBundle: MCPOAuthTokenBundle?

    public init(
        scopes: Set<String>? = nil,
        clientName: String? = nil,
        clientID: String? = nil,
        clientSecret: String? = nil,
        clientSecretExpiresAt: Date? = nil,
        tokenBundle: MCPOAuthTokenBundle? = nil
    ) {
        self.scopes = scopes
        self.clientName = clientName
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.clientSecretExpiresAt = clientSecretExpiresAt
        self.tokenBundle = tokenBundle
    }

    enum CodingKeys: String, CodingKey {
        case scopes
        case clientName            = "client_name"
        case clientID              = "client_id"
        case clientSecret          = "client_secret"
        case clientSecretExpiresAt = "client_secret_expires_at"
        case tokenBundle           = "token_bundle"
    }
}

public enum MCPHTTPAuthConfig: Sendable, Hashable {
    case none
    case bearer(token: String)
    case oauth(MCPOAuthConfig)
}

extension MCPHTTPAuthConfig: Codable {
    enum CodingKeys: String, CodingKey {
        case type, token, oauth
    }

    enum AuthType: String, Codable {
        case none, bearer, oauth
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(AuthType.self, forKey: .type)
        switch type {
        case .none:
            self = .none
        case .bearer:
            let token = try container.decode(String.self, forKey: .token)
            self = .bearer(token: token)
        case .oauth:
            let oauth = try container.decode(MCPOAuthConfig.self, forKey: .oauth)
            self = .oauth(oauth)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none:
            try container.encode(AuthType.none, forKey: .type)
        case .bearer(let token):
            try container.encode(AuthType.bearer, forKey: .type)
            try container.encode(token, forKey: .token)
        case .oauth(let oauth):
            try container.encode(AuthType.oauth, forKey: .type)
            try container.encode(oauth, forKey: .oauth)
        }
    }
}

public struct MCPHTTPTransportConfig: Sendable, Hashable, Codable {
    public let url: URL
    public let headers: [String: String]
    public let auth: MCPHTTPAuthConfig

    public init(
        url: URL,
        headers: [String: String] = [:],
        auth: MCPHTTPAuthConfig = .none
    ) {
        self.url = url
        self.headers = headers
        self.auth = auth
    }

    public var isValidEndpoint: Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil, let scheme = url.scheme?.lowercased() else {
            return false
        }
        if scheme == "https" { return true }
        guard scheme == "http" else { return false }
        if ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host) { return true }
        return headers.isEmpty && auth == .none && url.query == nil
    }

    enum CodingKeys: String, CodingKey {
        case url, headers, auth
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.url = try container.decode(URL.self, forKey: .url)
        self.headers = try container.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
        self.auth = try container.decodeIfPresent(MCPHTTPAuthConfig.self, forKey: .auth) ?? .none
    }
}

public enum MCPTransportConfig: Sendable, Hashable {
    case stdio(MCPStdioTransportConfig)
    case http(MCPHTTPTransportConfig)
}

public struct MCPServerConfig: Sendable, Hashable {
    public let name: String
    public let transport: MCPTransportConfig
    public let allowedTools: Set<String>?
    public let handshakeTimeout: TimeInterval
    public let callTimeout: TimeInterval
    public let maxRestarts: Int
    public let restartWindow: TimeInterval

    public init(
        name: String,
        transport: MCPTransportConfig,
        allowedTools: Set<String>? = nil,
        handshakeTimeout: TimeInterval = 10,
        callTimeout: TimeInterval = 15,
        maxRestarts: Int = 3,
        restartWindow: TimeInterval = 60
    ) {
        self.name = name
        self.transport = transport
        self.allowedTools = allowedTools
        self.handshakeTimeout = handshakeTimeout
        self.callTimeout = callTimeout
        self.maxRestarts = maxRestarts
        self.restartWindow = restartWindow
    }

    public init(
        name: String,
        executableURL: URL,
        arguments: [String],
        environment: [String: String],
        allowedTools: Set<String>? = nil,
        handshakeTimeout: TimeInterval = 10,
        callTimeout: TimeInterval = 15,
        maxRestarts: Int = 3,
        restartWindow: TimeInterval = 60
    ) {
        self.init(
            name: name,
            transport: .stdio(MCPStdioTransportConfig(
                executableURL: executableURL,
                arguments: arguments,
                environment: environment
            )),
            allowedTools: allowedTools,
            handshakeTimeout: handshakeTimeout,
            callTimeout: callTimeout,
            maxRestarts: maxRestarts,
            restartWindow: restartWindow
        )
    }
}

public extension MCPServerConfig {
    var stdioTransport: MCPStdioTransportConfig? {
        if case .stdio(let cfg) = transport { return cfg }
        return nil
    }

    var httpTransport: MCPHTTPTransportConfig? {
        if case .http(let cfg) = transport { return cfg }
        return nil
    }

    var transportKind: MCPTransportKind {
        switch transport {
        case .stdio: return .stdio
        case .http:  return .http
        }
    }

    var httpAuthSummary: MCPAuthSummary? {
        guard case .http(let http) = transport else { return nil }
        switch http.auth {
        case .none:
            return MCPAuthSummary.none
        case .bearer:
            return .bearer
        case .oauth(let cfg):
            guard let bundle = cfg.tokenBundle else { return .oauthNotAuthorized }
            if let expiresAt = bundle.expiresAt, expiresAt <= Date() {
                return .oauthExpired
            }
            return .oauthAuthorized
        }
    }
}

public enum MCPTransportKind: String, Sendable, Equatable, Hashable {
    case stdio
    case http
}

public enum MCPAuthSummary: Sendable, Equatable, Hashable {
    case none
    case bearer
    case oauthNotAuthorized
    case oauthAuthorized
    case oauthExpired
}

extension MCPServerConfig: Codable {
    enum CodingKeys: String, CodingKey {
        case name
        case type
        case allowedTools     = "allowed_tools"
        case handshakeTimeout = "handshake_timeout"
        case callTimeout      = "call_timeout"
        case maxRestarts      = "max_restarts"
        case restartWindow    = "restart_window"
        case executableURL    = "executable"
        case arguments
        case environment
        case http
    }

    enum TransportKind: String, Codable {
        case stdio, http
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decode(String.self, forKey: .name)
        self.allowedTools = try container.decodeIfPresent(Set<String>.self, forKey: .allowedTools)
        self.handshakeTimeout = try container.decodeIfPresent(TimeInterval.self, forKey: .handshakeTimeout) ?? 10
        self.callTimeout = try container.decodeIfPresent(TimeInterval.self, forKey: .callTimeout) ?? 15
        self.maxRestarts = try container.decodeIfPresent(Int.self, forKey: .maxRestarts) ?? 3
        self.restartWindow = try container.decodeIfPresent(TimeInterval.self, forKey: .restartWindow) ?? 60

        let kind = try container.decodeIfPresent(TransportKind.self, forKey: .type) ?? .stdio

        switch kind {
        case .stdio:
            guard let exec = try container.decodeIfPresent(URL.self, forKey: .executableURL) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .executableURL,
                    in: container,
                    debugDescription: "stdio MCP server requires 'executable'"
                )
            }
            let args = try container.decodeIfPresent([String].self, forKey: .arguments) ?? []
            let env = try container.decodeIfPresent([String: String].self, forKey: .environment) ?? [:]
            self.transport = .stdio(MCPStdioTransportConfig(
                executableURL: exec,
                arguments: args,
                environment: env
            ))
        case .http:
            let http = try container.decode(MCPHTTPTransportConfig.self, forKey: .http)
            self.transport = .http(http)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(allowedTools, forKey: .allowedTools)
        try container.encode(handshakeTimeout, forKey: .handshakeTimeout)
        try container.encode(callTimeout, forKey: .callTimeout)
        try container.encode(maxRestarts, forKey: .maxRestarts)
        try container.encode(restartWindow, forKey: .restartWindow)

        switch transport {
        case .stdio(let stdio):
            try container.encode(TransportKind.stdio, forKey: .type)
            try container.encode(stdio.executableURL, forKey: .executableURL)
            try container.encode(stdio.arguments, forKey: .arguments)
            try container.encode(stdio.environment, forKey: .environment)
        case .http(let http):
            try container.encode(TransportKind.http, forKey: .type)
            try container.encode(http, forKey: .http)
        }
    }
}

extension MCPServerConfig {
    func hasSameAccessPolicy(as current: MCPServerConfig) -> Bool {
        guard name == current.name, allowedTools == current.allowedTools else { return false }
        if transport == current.transport { return true }
        guard let original = httpTransport, let latest = current.httpTransport,
              original.url == latest.url, original.headers == latest.headers,
              case .oauth(let first) = original.auth, case .oauth(let second) = latest.auth else { return false }
        return first.clientID == second.clientID && first.clientSecret == second.clientSecret
            && first.clientName == second.clientName && first.scopes == second.scopes
            && first.clientSecretExpiresAt == second.clientSecretExpiresAt
            && first.tokenBundle != nil && second.tokenBundle != nil
    }
}

public enum MCPSupervisorState: Sendable, Equatable, Hashable {
    case idle
    case starting
    case ready
    case failed(String)
    case stopped
}

public struct MCPToolDescriptor: Sendable, Hashable, Identifiable {
    public var id: String { "\(server)/\(name)" }
    public let server: String
    public let name: String
    public let title: String?
    public let description: String?
    public let inputSchemaJSON: Data?
    public let readOnlyHint: Bool?

    public init(
        server: String,
        name: String,
        title: String? = nil,
        description: String? = nil,
        inputSchemaJSON: Data? = nil,
        readOnlyHint: Bool? = nil
    ) {
        self.server = server
        self.name = name
        self.title = title
        self.description = description
        self.inputSchemaJSON = inputSchemaJSON
        self.readOnlyHint = readOnlyHint
    }
}

public struct MCPToolResult: Sendable, Hashable {
    public let isError: Bool
    public let textContent: String
    public let latencyMS: Int

    public init(isError: Bool, textContent: String, latencyMS: Int) {
        self.isError = isError
        self.textContent = textContent
        self.latencyMS = latencyMS
    }

    func meetingLinks(server: String, tool: String) -> [LinkMention] {
        guard !isError else { return [] }
        var links: [LinkMention] = []
        var seen: Set<URL> = []
        for url in LinkExtractor.urls(in: String(textContent.prefix(32_768))) {
            guard let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
                  url.host != nil, url.user == nil, url.password == nil,
                  var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { continue }
            parts.query = nil
            parts.fragment = nil
            guard let clean = parts.url, seen.insert(clean).inserted else { continue }
            links.append(LinkExtractor.mention(from: clean, sourceLabel: "MCP · \(server).\(tool)"))
            if links.count == 25 { break }
        }
        return links
    }
}

public struct MCPToolCallRecord: Sendable, Hashable, Identifiable {
    public let id: UUID
    public let server: String
    public let tool: String
    public let startedAt: Date
    public let latencyMS: Int
    public let ok: Bool
    public let detail: String?

    public init(
        id: UUID = UUID(),
        server: String,
        tool: String,
        startedAt: Date,
        latencyMS: Int,
        ok: Bool,
        detail: String? = nil
    ) {
        self.id = id
        self.server = server
        self.tool = tool
        self.startedAt = startedAt
        self.latencyMS = latencyMS
        self.ok = ok
        self.detail = detail
    }
}

public struct MCPServerSnapshot: Sendable, Hashable, Identifiable {
    public var id: String { name }
    public let name: String
    public let state: MCPSupervisorState
    public let toolCount: Int
    public let lastError: String?

    public init(
        name: String,
        state: MCPSupervisorState,
        toolCount: Int,
        lastError: String? = nil
    ) {
        self.name = name
        self.state = state
        self.toolCount = toolCount
        self.lastError = lastError
    }
}

public enum MCPSupervisorError: Error, Sendable, CustomStringConvertible, Equatable {
    case launchFailed(String)
    case handshakeTimeout
    case callTimeout
    case serverNotReady
    case toolNotFound(String)
    case toolNotAllowed(String)
    case transport(String)
    case httpAuthFailed(String)

    public var description: String {
        switch self {
        case .launchFailed(let msg):    return "launch_failed: \(msg)"
        case .handshakeTimeout:         return "handshake_timeout"
        case .callTimeout:              return "call_timeout"
        case .serverNotReady:           return "server_not_ready"
        case .toolNotFound(let name):   return "tool_not_found: \(name)"
        case .toolNotAllowed(let name): return "tool_not_allowed: \(name)"
        case .transport(let msg):       return "transport: \(msg)"
        case .httpAuthFailed(let msg):  return "http_auth_failed: \(msg)"
        }
    }
}
