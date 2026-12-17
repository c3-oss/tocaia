import Foundation
import Testing
@testable import TocaiaCore

@Suite("TocaiaOAuthDelegate")
struct TocaiaOAuthDelegateTests {
    @Test("redirectURI uses the reserved loopback port and supplied path")
    func redirectURIIsLoopback() async throws {
        let port = try LoopbackCallbackServer.reservePort()
        let delegate = TocaiaOAuthDelegate(reservedPort: port, path: "/oauth-callback", timeout: 5) { _ in }
        let uri = delegate.redirectURI
        #expect(uri.scheme == "http")
        #expect(uri.host == "127.0.0.1")
        #expect(uri.path == "/oauth-callback")
        #expect(uri.port == Int(port))
    }

    @Test("presentAuthorizationURL invokes openURL and returns the captured redirect")
    func presentReturnsCapturedRedirect() async throws {
        let port = try LoopbackCallbackServer.reservePort()
        let opened = OpenedURLBox()
        let delegate = TocaiaOAuthDelegate(reservedPort: port, timeout: 5) { url in
            opened.value = url
            Task.detached {
                try? await Task.sleep(nanoseconds: 50_000_000)
                let callback = URL(string: "http://127.0.0.1:\(port)/callback?code=ok&state=42")!
                _ = try? await URLSession(configuration: .ephemeral).data(for: URLRequest(url: callback))
            }
        }

        let auth = URL(string: "https://as.example.com/authorize?client_id=x")!
        let received = try await delegate.presentAuthorizationURL(auth)
        #expect(opened.value?.absoluteString == auth.absoluteString)
        let comps = URLComponents(url: received, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        #expect(items.first { $0.name == "code" }?.value == "ok")
        #expect(items.first { $0.name == "state" }?.value == "42")
    }
}

private final class OpenedURLBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: URL?
    var value: URL? {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
