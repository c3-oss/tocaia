import Foundation
import Testing
@testable import TocaiaCore

@Suite("Provider connection probes")
struct ProviderConnectionProbeTests {
    @Test("A socket connection alone cannot confirm the transcription settings")
    func connectionIsNotConfirmation() async {
        let events = AsyncStream<RealtimeTranscriptEvent>.makeStream()
        events.continuation.yield(.connected)
        events.continuation.yield(.error(message: "Invalid session"))
        events.continuation.finish()
        let outcome = await ProviderConnectionProbe.awaitConfirmation(events.stream)
        #expect(outcome == .failed)
    }

    @Test("An acknowledged session succeeds before disconnect")
    func confirmedSession() async {
        let events = AsyncStream<RealtimeTranscriptEvent>.makeStream()
        events.continuation.yield(.connected)
        events.continuation.yield(.ready)
        events.continuation.yield(.disconnected)
        events.continuation.finish()
        let outcome = await ProviderConnectionProbe.awaitConfirmation(events.stream)
        #expect(outcome == .ready)
    }

    @Test("A closed session without acknowledgment fails")
    func closedSession() async {
        let events = AsyncStream<RealtimeTranscriptEvent>.makeStream()
        events.continuation.yield(.connected)
        events.continuation.finish()
        let outcome = await ProviderConnectionProbe.awaitConfirmation(events.stream)
        #expect(outcome == .disconnected)
    }

    @Test("An unresponsive session has a bounded wait")
    func timeout() async {
        let events = AsyncStream<RealtimeTranscriptEvent>.makeStream()
        events.continuation.yield(.connected)
        let outcome = await ProviderConnectionProbe.awaitConfirmation(events.stream, timeout: 0.02)
        #expect(outcome == .timedOut)
    }

    @Test("Chat tests use the injected transport and require a completion")
    func chatCompletion() async throws {
        let settings = URLSessionConfiguration.ephemeral
        settings.protocolClasses = [ProbeTransport.self]
        let session = URLSession(configuration: settings)
        defer { session.invalidateAndCancel() }
        let credentials = LLMCredentials.inMemory(rawKey: "test")
        for path in ["ready", "empty"] {
            let url = try #require(URL(string: "https://probe.invalid/\(path)"))
            let config = LLMConfig(providerID: .custom, baseURL: url, model: "test")
            let outcome = await ProviderConnectionProbe.chat(
                config: config, credentials: credentials, urlSession: session
            )
            #expect(outcome == (path == "ready" ? .ready : .failed))
        }
    }
}

private final class ProbeTransport: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let body = url.path == "/ready/chat/completions"
            ? #"{"choices":[{"message":{"role":"assistant","content":"OK"}}]}"#
            : #"{"choices":[]}"#
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
