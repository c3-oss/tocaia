import Foundation
import Testing
@testable import TocaiaCore

@Suite("LoopbackCallbackServer")
struct LoopbackCallbackServerTests {
    @Test("start returns a usable loopback redirect URI")
    func startReturnsRedirectURI() throws {
        let server = try LoopbackCallbackServer.start(timeout: 5)
        defer { server.close() }
        let url = server.redirectURI
        #expect(url.scheme == "http")
        #expect(url.host == "127.0.0.1")
        #expect(url.path == "/callback")
        #expect((url.port ?? 0) > 0)
    }

    @Test("waitForCallback resolves with the request URL on first hit")
    func waitForCallbackResolves() async throws {
        let server = try LoopbackCallbackServer.start(timeout: 5)
        defer { server.close() }

        let port = server.redirectURI.port ?? 0
        let hit = URL(string: "http://127.0.0.1:\(port)/callback?code=abc123&state=xyz")!

        Task {
            try? await Task.sleep(nanoseconds: 50_000_000)
            let config = URLSessionConfiguration.ephemeral
            let session = URLSession(configuration: config)
            _ = try? await session.data(for: URLRequest(url: hit))
        }

        let received = try await server.waitForCallback()
        let comps = URLComponents(url: received, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        #expect(items.first { $0.name == "code" }?.value == "abc123")
        #expect(items.first { $0.name == "state" }?.value == "xyz")
    }

    @Test("close before callback causes waitForCallback to throw cancelled")
    func closeCancelsWait() async throws {
        let server = try LoopbackCallbackServer.start(timeout: 5)

        Task {
            try? await Task.sleep(nanoseconds: 30_000_000)
            server.close()
        }

        await #expect(throws: LoopbackCallbackServer.Failure.cancelled) {
            _ = try await server.waitForCallback()
        }
    }

    @Test("timeout throws when no request arrives within the window")
    func timeoutFiresWithoutRequest() async throws {
        let server = try LoopbackCallbackServer.start(timeout: 0.1)
        defer { server.close() }

        await #expect(throws: LoopbackCallbackServer.Failure.timeout) {
            _ = try await server.waitForCallback()
        }
    }

    @Test("reservePort returns a non-zero loopback port")
    func reservePortReturnsPort() throws {
        let port = try LoopbackCallbackServer.reservePort()
        #expect(port > 0)
    }

    @Test("explicit port binding round-trips through assigned port")
    func explicitPortRoundTrip() throws {
        let reserved = try LoopbackCallbackServer.reservePort()
        let server = try LoopbackCallbackServer.start(port: reserved, timeout: 1)
        defer { server.close() }
        #expect((server.redirectURI.port ?? 0) == Int(reserved))
    }

    @Test("a fast browser redirect is buffered and path prefixes do not match")
    func earlyCallback() async throws {
        let server = try LoopbackCallbackServer.start(timeout: 1)
        defer { server.close() }
        let session = URLSession(configuration: .ephemeral)
        let invalid = server.redirectURI.appendingPathComponent("extra")
        let (_, response) = try await session.data(from: invalid)
        #expect((response as? HTTPURLResponse)?.statusCode == 404)
        let valid = server.redirectURI.appending(queryItems: [URLQueryItem(name: "code", value: "ok")])
        _ = try await session.data(from: valid)
        #expect(try await server.waitForCallback() == valid)
    }
}
