import Foundation
import MCP
import Testing
import os
@testable import TocaiaCore

@Suite("LLM pipeline", .serialized)
struct LLMPipelineTests {
    private let transcript = TestTranscript()
    private let credentials: LLMCredentials
    private let config: LLMConfigStore
    private let session: URLSession
    private let events = OSAllocatedUnfairLock(initialState: [String]())

    init() throws {
        let store = ConfigFileStore.inMemory()
        credentials = LLMCredentials(store: store)
        config = LLMConfigStore(store: store)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ChatProtocol.self]
        session = URLSession(configuration: configuration)
        try config.update(.init(
            providerID: .custom, baseURL: URL(string: "https://chat.invalid/v1")!, model: "test"
        ), apiKey: "synthetic")
    }

    private func makeService(mcpHost: (any MCPHostService)? = nil) -> LLMSuggestionService {
        LLMSuggestionService(
            credentials: credentials,
            configStore: config,
            transcript: transcript,
            mcpHost: mcpHost,
            wordThreshold: 1,
            urlSession: session,
            telemetryHook: { [events] event in events.withLock { $0.append(event) } }
        )
    }

    @Test("A final question shortens the quiet period without extending faster configurations")
    func questionLatency() {
        for text in [
            "Qual era o limite?  ", "Confirmado？", "Ele perguntou “já saiu?”", "(É hoje?!)",
            #"She asked "ready?"."#, "「今日ですか？」", "Qual é o valor", "O que significa SLA",
            "Onde fica o contrato", "Falta um ponto. HOW do we roll back", "Can you verify the date",
            "Qual foi o limite aprovado.", "“Qual foi o limite aprovado.”", "(Qual é a data).  ",
            "What was the approved limit.", "One more thing. (Where is the contract.)",
            #"One question: "What is the deadline"."#,
        ] {
            #expect(LLMSuggestionService.flushDelay(after: text, quietPeriod: 8) == 1.5)
            #expect(LLMSuggestionService.flushDelay(after: text, quietPeriod: 0.5) == 0.5)
        }
    }

    @Test("Statements and answered questions retain the configured quiet period")
    func statementLatency() {
        for text in [
            "", "Tudo bem? Já resolvi.", "Qual é o prazo? Já confirmei", "Como combinamos ontem",
            "Quando o contrato chegar vamos assinar", "O que fizemos funcionou", "A data é amanhã",
            "What we decided today", "How we shipped it", "You can verify the date", "Ready? Yes",
            "Qual foi o limite aprovado. Foram dez.", "“Qual é a data?” (É amanhã.)",
            "What was the approved limit? It was ten.", "The limit was approved.", "Como combinamos!",
        ] {
            #expect(LLMSuggestionService.flushDelay(after: text, quietPeriod: 8) == 8)
        }
    }

    @Test("An in-flight flush defers one more request with the latest finals")
    func coalescesPendingWork() async throws {
        let suggestions = makeService()
        suggestions.start()
        transcript.emit("first")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        transcript.emit("second")
        try await waitFor { events.withLock { $0.contains("flush_deferred") } }
        try ChatProtocol.reply(content: #"{"skip":true,"reason":"sensitive"}"#)
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: #"{"title":"Second","body":"Result"}"#)
        try await waitFor { await suggestions.recent.count == 1 }
        let titles = await suggestions.recent.map(\.title)
        #expect(titles == ["Second"])
        let diagnostics = events.withLock { $0 }
        #expect(!diagnostics.joined().contains("sensitive"))
        #expect(diagnostics.filter { $0 == "flush_requested" }.count == 2)
        await suggestions.stop()
        let recent = await suggestions.recent
        #expect(recent.isEmpty)
    }

    @Test("Adding or rotating credentials mid-meeting starts a fresh transcript window")
    func liveCredentials() async throws {
        try credentials.setKey(nil)
        let suggestions = makeService()
        suggestions.start()
        transcript.emit("before configuration")
        try await waitFor { events.withLock { $0.contains("llm_key_missing") } }
        #expect(ChatProtocol.pendingCount == 0)

        try credentials.setKey("synthetic-first")
        transcript.emit("enabled")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        #expect(try ChatProtocol.requestTranscript() == "[You] enabled")
        try ChatProtocol.reply(content: #"{"skip":true}"#)
        try await waitFor { events.withLock { $0.contains("skip:model") } }

        try credentials.setKey("synthetic-second")
        transcript.emit("rotated")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        #expect(try ChatProtocol.requestTranscript() == "[You] rotated")

        let destination = URL(string: "https://other.invalid/v1")!
        try config.update(.init(providerID: .custom, baseURL: destination, model: "test"), apiKey: "synthetic-second")
        transcript.emit("switched")
        try await waitFor { ChatProtocol.pendingCount == 1 && ChatProtocol.pendingHost == destination.host }
        #expect(try ChatProtocol.requestTranscript() == "[You] switched")
        try ChatProtocol.reply(content: #"{"title":"Fresh","body":"Only current words"}"#)
        try await waitFor { await suggestions.recent.count == 1 }
        await suggestions.stop()
    }

    @Test("Suspend and stop cancel outstanding requests across resume and restart")
    func invalidation() async throws {
        let suggestions = makeService()
        suggestions.start()
        transcript.emit("before pause")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        await suggestions.suspend()
        await suggestions.resume()
        try await waitFor { ChatProtocol.pendingCount == 0 }
        transcript.emit("after resume")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        await suggestions.stop()
        suggestions.start()
        try await waitFor { ChatProtocol.pendingCount == 0 }
        transcript.emit("new meeting")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: #"{"title":"New meeting","body":"Result"}"#)
        try await waitFor { await suggestions.recent.count == 1 }
        let titles = await suggestions.recent.map(\.title)
        #expect(titles == ["New meeting"])
        await suggestions.stop()
    }

    @Test("Provider diagnostics retain status and omit response bodies")
    func redactedErrors() async throws {
        let suggestions = makeService()
        suggestions.start()
        transcript.emit("first")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: "sensitive", status: 401)
        try await waitFor { events.withLock { $0.contains("http_401") } }
        transcript.emit("second")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: "sensitive")
        try await waitFor { events.withLock { $0.contains("parse_failed") } }
        let diagnostics = events.withLock { $0 }
        #expect(!diagnostics.joined().contains("sensitive"))
        await suggestions.stop()
    }

    @Test("Only successful MCP calls from the active meeting deliver links")
    func meetingLinks() async throws {
        let host = PendingToolHost()
        let suggestions: any SuggestionService = makeService(mcpHost: host)
        let delivered = OSAllocatedUnfairLock(initialState: [LinkMention]())

        suggestions.start(initialContext: nil) { _ in Issue.record("Delivered a link after stop") }
        transcript.emit("first meeting")
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.requestLookup()
        try await waitFor { await host.waiting }
        await suggestions.stop()

        suggestions.start(initialContext: nil) { links in
            delivered.withLock { $0.append(contentsOf: links) }
        }
        await host.finish(path: "stale", isError: false)
        transcript.emit("second meeting")
        for (path, isError) in [("failed", true), ("active", false)] {
            try await waitFor { ChatProtocol.pendingCount == 1 }
            try ChatProtocol.requestLookup()
            try await waitFor { await host.waiting }
            await host.finish(path: path, isError: isError)
        }
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: #"{"skip":true}"#)
        try await waitFor { events.withLock { $0.contains("skip:model") } }
        await suggestions.stop()

        let urls = delivered.withLock { $0.compactMap { $0.url?.absoluteString } }
        #expect(urls == ["https://example.com/active"])
        let diagnostics = events.withLock { $0.joined() }
        #expect(!diagnostics.contains("example.com"))
        #expect(!diagnostics.contains("sensitive"))
    }

    @Test("A probe requires nonempty assistant content")
    func probeRejectsEmptyText() async throws {
        let client = try OpenAIChatClient.from(config: config.current, credentials: credentials, urlSession: session)
        let request = Task { try await client.probe(model: "test") }
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: "  ")
        await #expect(throws: OpenAIChatClientError.self) { try await request.value }
    }

    @Test("JSON decoding preserves Markdown and literal braces inside the answer")
    func wrappedContent() {
        let text = """
        ```json
        {"body":"Keep } and ```json verbatim"}
        ```
        """
        let object = OpenAIChatClient.decodeObject([String: String].self, from: text)
        #expect(object?["body"] == "Keep } and ```json verbatim")
    }

    @Test("Summaries preserve first and last decisions beyond 500 finals")
    func batchedSummary() async throws {
        let segments = (0..<501).map { index in
            TranscriptSegment(timestamp: .now, speaker: .me, text: "\(index) " + String(repeating: "a", count: 50))
        }
        let batches = MeetingSummarizer.transcriptBatches(segments)
        try #require(batches.count == 2)
        #expect(batches.joined(separator: "\n") == SuggestionPrompts.renderTranscript(segments))
        let summarizer = MeetingSummarizer(credentials: credentials, configStore: config, urlSession: session)
        let request = Task { await summarizer.summarize(transcript: segments) }
        for text in ["first", "last"] {
            try await waitFor { ChatProtocol.pendingCount == 1 }
            try ChatProtocol.reply(content: """
                {"decisions":[{"text":"\(text)"}],"actionItems":[{"text":"Review"}]}
                """)
        }
        let result = await request.value
        #expect(result?.isComplete == true)
        #expect(result?.decisions.map(\.text) == ["first", "last"])
        #expect(result?.actionItems.map(\.text) == ["Review"])
    }

    @Test("A summary preserves valid batches on either side of provider and parse errors")
    func partialSummary() async throws {
        let request = summarizeBatches(4)
        for (content, status) in [
            (#"{"contextBrief":"Opening","decisions":[{"text":"Ship"}]}"#, 200),
            ("unavailable", 503),
            ("invalid", 200),
            (#"{"contextBrief":"Closing","actionItems":[{"text":"Review"}]}"#, 200),
        ] {
            try await waitFor { ChatProtocol.pendingCount == 1 }
            try ChatProtocol.reply(content: content, status: status)
        }
        let result = await request.value
        #expect(result?.isComplete == false)
        #expect(result?.contextBrief == "Opening\nClosing")
        #expect(result?.decisions.map(\.text) == ["Ship"])
        #expect(result?.actionItems.map(\.text) == ["Review"])
    }

    @Test("A summary with no valid batch is unavailable")
    func unavailableSummary() async throws {
        let request = summarizeBatches(6)
        for content in [
            #"{"unexpected":true}"#, #"{"contextBrief":"  "}"#, #"{"decisions":[]}"#,
            #"{"contextBrief":null}"#, #"{"decisions":[],"actionItems":[]}"#
        ] {
            try await waitFor { ChatProtocol.pendingCount == 1 }
            try ChatProtocol.reply(content: content)
        }
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: "unavailable", status: 503)
        let result = await request.value
        #expect(result == nil)
    }

    @Test("An explicitly empty summary completes a meeting without actionable content")
    func emptySummary() async throws {
        let request = summarizeBatches(1)
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: #"{"contextBrief":"","decisions":[],"actionItems":[]}"#)
        let result = await request.value
        #expect(result?.isComplete == true)
        #expect(result?.contextBrief == nil)
    }

    @Test("A null brief with two empty lists preserves decisions and actions from other batches")
    func nullBriefBetweenBatches() async throws {
        let request = summarizeBatches(3)
        for content in [
            #"{"contextBrief":"Release","decisions":[{"text":"Ship"}]}"#,
            #"{"contextBrief":null,"decisions":[],"actionItems":[]}"#,
            #"{"actionItems":[{"text":"Publish"}]}"#
        ] {
            try await waitFor { ChatProtocol.pendingCount == 1 }
            try ChatProtocol.reply(content: content)
        }
        let result = await request.value
        #expect(result?.isComplete == true)
        #expect(result?.contextBrief == "Release")
        #expect(result?.decisions.map(\.text) == ["Ship"])
        #expect(result?.actionItems.map(\.text) == ["Publish"])
    }

    @Test("Cancellation stops the active summary batch and skips subsequent requests")
    func cancelledSummary() async throws {
        let previous = ChatProtocol.startedCount
        let request = summarizeBatches(3)
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try ChatProtocol.reply(content: #"{"decisions":[{"text":"Ship"}]}"#)
        try await waitFor { ChatProtocol.pendingCount == 1 }
        request.cancel()
        let result = await request.value
        try await waitFor { ChatProtocol.pendingCount == 0 }
        #expect(result == nil)
        #expect(ChatProtocol.startedCount == previous + 2)
    }

    @Test("Removing the chat key stops further summary requests and keeps the available brief")
    func removeKeyBetweenBatches() async throws {
        let previous = ChatProtocol.startedCount
        let request = summarizeBatches(2)
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            request.cancel()
        }
        defer { timeout.cancel() }
        try await waitFor { ChatProtocol.pendingCount == 1 }
        try credentials.setKey(nil)
        try ChatProtocol.reply(content: #"{"contextBrief":"Opening"}"#)
        let result = await request.value
        #expect(ChatProtocol.startedCount == previous + 1)
        #expect(result?.contextBrief == "Opening")
        #expect(result?.isComplete == false)
    }

    private func summarizeBatches(_ count: Int) -> Task<MeetingSummarizer.Summary?, Never> {
        let segment = TranscriptSegment(timestamp: .now, speaker: .me, text: String(repeating: "a", count: 13_000))
        let summarizer = MeetingSummarizer(credentials: credentials, configStore: config, urlSession: session)
        return Task { await summarizer.summarize(transcript: Array(repeating: segment, count: count)) }
    }

    @Test("Oversized multilingual segments split at scalar boundaries")
    func oversizedTranscriptSegment() {
        let segment = TranscriptSegment(timestamp: .now, speaker: .me, text: String(repeating: "Olá 👋", count: 5_000))
        let batches = MeetingSummarizer.transcriptBatches([segment])
        #expect(batches.allSatisfy { $0.utf8.count <= 24_000 })
        #expect(batches.joined() == SuggestionPrompts.renderTranscript([segment]))
    }

    private func waitFor(_ predicate: () async -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !(await predicate()) {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

private final class TestTranscript: TranscriptService {
    let events = Broadcast<TranscriptSegment>()
    var backlog: [TranscriptSegment] { [] }
    func stream() -> AsyncStream<TranscriptSegment> { events.subscribe() }

    func emit(_ text: String) {
        events.send(TranscriptSegment(timestamp: .now, speaker: .me, text: text))
    }
}

private actor PendingToolHost: MCPHostService {
    let registeredServers: [MCPServerSnapshot] = []
    let recentCalls: [MCPToolCallRecord] = []
    let availableTools = [MCPToolDescriptor(server: "docs", name: "lookup")]
    var meetingTools: [MCPToolDescriptor] { get async { availableTools } }
    private var pending: CheckedContinuation<MCPToolResult, Never>?
    var waiting: Bool { pending != nil }

    func callDuringMeeting(server: String, tool: String, arguments: [String: MCP.Value]?) async throws -> MCPToolResult {
        await withCheckedContinuation { pending = $0 }
    }

    func finish(path: String, isError: Bool) {
        pending?.resume(returning: MCPToolResult(
            isError: isError, textContent: "https://example.com/\(path)?key=sensitive", latencyMS: 1
        ))
        pending = nil
    }

    func call(server: String, tool: String, arguments: [String: MCP.Value]?) async throws -> MCPToolResult {
        Issue.record("Meeting lookup used a manual tool call")
        throw CancellationError()
    }

    nonisolated func serversStream() -> AsyncStream<[MCPServerSnapshot]> { .init { $0.finish() } }
    nonisolated func toolsStream() -> AsyncStream<[MCPToolDescriptor]> { .init { $0.finish() } }
    nonisolated func recentCallsStream() -> AsyncStream<MCPToolCallRecord> { .init { $0.finish() } }
    func boot(configs: [MCPServerConfig], oauthURLOpener: (@Sendable (URL) -> Void)?) async {}
    func shutdown() async {}
}

private final class ChatProtocol: URLProtocol, @unchecked Sendable {
    private static let pending = OSAllocatedUnfairLock(initialState: [ChatProtocol]())
    private static let started = OSAllocatedUnfairLock(initialState: 0)
    static var startedCount: Int { started.withLock { $0 } }
    static var pendingCount: Int { pending.withLock { $0.count } }
    static var pendingHost: String? { pending.withLock { $0.first?.request.url?.host } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.started.withLock { $0 += 1 }
        Self.pending.withLock { $0.append(self) }
    }

    override func stopLoading() {
        Self.pending.withLock { $0.removeAll { $0 === self } }
    }

    static func requestTranscript() throws -> String {
        let request = try #require(pending.withLock { $0.first?.request })
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            let bufferSize = 4_096
            var buffer = [UInt8](repeating: 0, count: bufferSize)
            while true {
                let count = stream.read(&buffer, maxLength: bufferSize)
                guard count > 0 else { break }
                body.append(contentsOf: buffer.prefix(count))
            }
        }
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let messages = try #require(object?["messages"] as? [[String: Any]])
        return try #require(messages.last?["content"] as? String)
    }

    static func reply(content: String, status: Int = 200) throws {
        try reply(message: ["role": "assistant", "content": content], status: status)
    }

    static func requestLookup() throws {
        try reply(message: [
            "role": "assistant",
            "tool_calls": [[
                "id": "lookup",
                "function": ["name": "docs__lookup", "arguments": #"{"query":"sensitive"}"#],
            ]],
        ], status: 200)
    }

    private static func reply(message: [String: Any], status: Int) throws {
        let item: ChatProtocol? = pending.withLock { $0.isEmpty ? nil : $0.removeFirst() }
        let task = try #require(item)
        let url = try #require(task.request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        let data = try JSONSerialization.data(withJSONObject: ["choices": [["message": message]]])
        task.client?.urlProtocol(task, didReceive: response, cacheStoragePolicy: .notAllowed)
        task.client?.urlProtocol(task, didLoad: data)
        task.client?.urlProtocolDidFinishLoading(task)
    }
}
