import Foundation
import MCP

public actor TocaiaOAuthDelegate: OAuthAuthorizationDelegate {
    public nonisolated let redirectURI: URL

    private let openURL: @Sendable (URL) -> Void
    private let reservedPort: UInt16
    private let path: String
    private let timeout: TimeInterval

    public init(
        reservedPort: UInt16,
        path: String = "/callback",
        timeout: TimeInterval = 300,
        openURL: @escaping @Sendable (URL) -> Void
    ) {
        self.reservedPort = reservedPort
        self.path = path
        self.timeout = timeout
        self.openURL = openURL
        self.redirectURI = URL(string: "http://127.0.0.1:\(reservedPort)\(path)")!
    }

    public func presentAuthorizationURL(_ url: URL) async throws -> URL {
        let listener = try LoopbackCallbackServer.start(
            port: reservedPort,
            path: path,
            timeout: timeout
        )
        defer { listener.close() }
        openURL(url)
        return try await listener.waitForCallback()
    }
}
