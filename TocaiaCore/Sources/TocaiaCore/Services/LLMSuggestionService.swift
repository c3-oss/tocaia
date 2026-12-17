import CryptoKit
import Foundation
import MCP
import os

public final class LLMSuggestionService: SuggestionService, @unchecked Sendable {
    public typealias TelemetryHook = @Sendable (_ message: String) -> Void

    private struct Destination: Equatable {
        let config: LLMConfig
        let credentialID: SHA256.Digest?
    }

    private let credentials: LLMCredentials
    private let configStore: LLMConfigStore
    private let transcript: any TranscriptService
    private let mcpHost: (any MCPHostService)?
    private let feedbackStore: (any SuggestionFeedbackStore)?
    private let urlSession: URLSession
    private let debounceSeconds: TimeInterval
    private let wordThreshold: Int
    private let contextWindowSize: Int
    private let feedbackDigestLimit: Int
    private let maxTokens: Int
    private let maxToolIterations: Int
    private let toolResultCharCap: Int
    private let temperature: Double
    private let reasoningEffort: String
    private let telemetryHook: TelemetryHook?

    private let lock = OSAllocatedUnfairLock()
    private var streamTask: Task<Void, Never>?
    private var subscription: UUID?
    private var contextDestination: Destination?
    private var debounceTask: Task<Void, Never>?
    private var contextWindow: [TranscriptSegment] = []
    private var pendingWords = 0
    private var recentList: [Suggestion] = []
    private var generation = 0
    private var running = false
    private var requestTask: Task<Void, Never>?
    private var flushPending = false
    private var initialContext: String?
    private var onMeetingLinks: MeetingLinksHandler?
    private let suggestionBroadcast = Broadcast<Suggestion>()
    private let log = Logger(subsystem: "app.tocaia.Tocaia", category: "llm.suggestions")

    public init(
        credentials: LLMCredentials,
        configStore: LLMConfigStore,
        transcript: any TranscriptService,
        mcpHost: (any MCPHostService)? = nil,
        feedbackStore: (any SuggestionFeedbackStore)? = nil,
        debounceSeconds: TimeInterval = 8,
        wordThreshold: Int = 200,
        contextWindowSize: Int = 40,
        feedbackDigestLimit: Int = 8,
        maxTokens: Int = 2000,
        maxToolIterations: Int = 5,
        toolResultCharCap: Int = 4_000,
        temperature: Double = 0.2,
        reasoningEffort: String = "low",
        urlSession: URLSession = .shared,
        telemetryHook: TelemetryHook? = nil
    ) {
        self.credentials = credentials
        self.configStore = configStore
        self.transcript = transcript
        self.mcpHost = mcpHost
        self.feedbackStore = feedbackStore
        self.urlSession = urlSession
        self.debounceSeconds = debounceSeconds
        self.wordThreshold = wordThreshold
        self.contextWindowSize = max(1, contextWindowSize)
        self.feedbackDigestLimit = feedbackDigestLimit
        self.maxTokens = maxTokens
        self.maxToolIterations = max(1, maxToolIterations)
        self.toolResultCharCap = max(0, toolResultCharCap)
        self.temperature = temperature
        self.reasoningEffort = reasoningEffort
        self.telemetryHook = telemetryHook
    }

    public var recent: [Suggestion] {
        get async { lock.withLock { recentList } }
    }

    public func stream() -> AsyncStream<Suggestion> {
        suggestionBroadcast.subscribe()
    }

    public func simulate(_ suggestion: Suggestion) {
        lock.withLock { recentList.insert(suggestion, at: 0) }
        suggestionBroadcast.send(suggestion)
    }

    public func start(initialContext: String? = nil) {
        begin(initialContext: initialContext, onMeetingLinks: nil)
    }

    public func start(initialContext: String?, onMeetingLinks: @escaping MeetingLinksHandler) {
        begin(initialContext: initialContext, onMeetingLinks: onMeetingLinks)
    }

    private func begin(initialContext: String?, onMeetingLinks: MeetingLinksHandler?) {
        let context = initialContext?.trimmingCharacters(in: .whitespacesAndNewlines)
        lock.withLock {
            guard !running else { return }
            running = true
            self.initialContext = (context?.isEmpty ?? true) ? nil : context
            self.onMeetingLinks = onMeetingLinks
            subscribeLocked()
        }
    }

    private func subscribeLocked() {
        let stream = transcript.stream()
        let id = UUID()
        subscription = id
        streamTask = Task { [weak self] in
            for await segment in stream {
                if Task.isCancelled { return }
                if segment.isFinal { self?.handleFinalSegment(segment, subscription: id) }
            }
        }
    }

    public func stop() async {
        invalidate(stopping: true)
    }

    public func suspend() async {
        invalidate(stopping: false)
    }

    private func invalidateRequestsLocked() -> [Task<Void, Never>?] {
        generation &+= 1
        let tasks = [debounceTask, requestTask]
        debounceTask = nil
        requestTask = nil
        pendingWords = 0
        flushPending = false
        return tasks
    }

    private func invalidate(stopping: Bool) {
        let tasks = lock.withLock {
            let tasks = [streamTask] + invalidateRequestsLocked()
            streamTask = nil
            subscription = nil
            if stopping {
                contextDestination = nil
                contextWindow = []
                recentList = []
                initialContext = nil
                onMeetingLinks = nil
                running = false
            }
            return tasks
        }
        for task in tasks { task?.cancel() }
    }

    public func resume() async {
        lock.withLock {
            guard running, streamTask == nil else { return }
            subscribeLocked()
        }
    }

    private func currentDestination() -> (destination: Destination, key: String?) {
        let config = configStore.current
        guard let key = credentials.currentKey(for: config.baseURL),
              !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return (Destination(config: config, credentialID: nil), nil)
        }
        let digest = SHA256.hash(data: Data(key.utf8))
        return (Destination(config: config, credentialID: digest), key)
    }

    private static let questionOpenings: Set<String> = [
        "qual é", "qual era", "qual foi", "qual o", "qual a", "quais são", "quais foram",
        "quem é", "quem foi", "quem pode", "quem vai", "onde fica", "onde está", "quando é", "quando será",
        "como faço", "como posso", "como podemos", "como funciona", "quanto custa", "por que",
        "what is", "what are", "what was", "what do", "what should", "who is", "where is", "where are", "when is",
        "why is", "how do", "how does", "how can", "can you", "could you", "do we", "is there",
    ]

    static func flushDelay(after text: String, quietPeriod: TimeInterval) -> TimeInterval {
        guard quietPeriod > 1.5 else { return quietPeriod }
        let closers = "\"'”’»›)]}）】」』.。"
        let ending = text.last { !$0.isWhitespace && !closers.contains($0) && !"!…！,;:".contains($0) }
        if ending == "?" || ending == "？" { return 1.5 }

        guard let end = text.lastIndex(where: { !$0.isWhitespace && !closers.contains($0) }) else {
            return quietPeriod
        }
        let trimmed = text[...end]
        let boundary = trimmed.lastIndex { ".!?。！？,;:…\n".contains($0) }
        let start = boundary.map { trimmed.index(after: $0) } ?? trimmed.startIndex
        let clause = trimmed[start...].drop { $0.isWhitespace || "\"'“‘«‹([{（【「『".contains($0) }
        let words = clause.prefix(80).lowercased().split(maxSplits: 3, whereSeparator: \.isWhitespace)
        guard words.count >= 3 else { return quietPeriod }
        let opening = words.prefix(2).joined(separator: " ")
        if opening == "o que", ["é", "significa", "falta"].contains(String(words[2])) { return 1.5 }
        return questionOpenings.contains(opening) ? 1.5 : quietPeriod
    }

    private func handleFinalSegment(_ segment: TranscriptSegment, subscription id: UUID) {
        let words = segment.text.split(whereSeparator: \.isWhitespace).count
        guard words > 0 else { return }
        let destination = currentDestination().destination
        let cancelled: [Task<Void, Never>?]? = lock.withLock {
            guard subscription == id else { return nil }
            var tasks: [Task<Void, Never>?]?
            if contextDestination != destination {
                tasks = invalidateRequestsLocked()
                contextDestination = destination
                contextWindow = []
            }
            guard destination.credentialID != nil else { return tasks }
            contextWindow.append(segment)
            if contextWindow.count > contextWindowSize {
                contextWindow.removeFirst(contextWindow.count - contextWindowSize)
            }
            pendingWords += words
            guard !flushPending else { return tasks }
            debounceTask?.cancel()
            let delay = pendingWords >= wordThreshold ? 0
                : Self.flushDelay(after: segment.text, quietPeriod: debounceSeconds)
            let epoch = generation
            debounceTask = Task { [weak self] in
                if delay > 0 {
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                }
                self?.requestFlush(epoch: epoch)
            }
            return tasks
        }
        if let cancelled {
            for task in cancelled { task?.cancel() }
            if destination.credentialID == nil { telemetryHook?("llm_key_missing") }
        }
    }

    private func requestFlush(epoch: Int) {
        let deferred = lock.withLock {
            guard generation == epoch, !Task.isCancelled else { return false }
            debounceTask = nil
            if requestTask != nil {
                flushPending = true
                return true
            }
            beginRequestLocked(epoch: epoch)
            return false
        }
        if deferred { telemetryHook?("flush_deferred") }
    }

    private func beginRequestLocked(epoch: Int) {
        let snapshot = contextWindow
        let context = initialContext
        pendingWords = 0
        flushPending = false
        requestTask = Task { [weak self] in
            guard let self else { return }
            await self.flush(snapshot: snapshot, context: context, epoch: epoch)
            self.lock.withLock {
                guard self.generation == epoch else { return }
                self.requestTask = nil
                if self.flushPending { self.beginRequestLocked(epoch: epoch) }
            }
        }
    }

    private func activeProvider(_ epoch: Int) -> (config: LLMConfig, key: String)? {
        guard !Task.isCancelled else { return nil }
        let (destination, key) = currentDestination()
        guard let key, lock.withLock({ generation == epoch && contextDestination == destination }) else {
            return nil
        }
        return (destination.config, key)
    }

    private func active(_ epoch: Int) -> Bool {
        activeProvider(epoch) != nil
    }

    private func flush(snapshot: [TranscriptSegment], context: String?, epoch: Int) async {
        guard let (config, key) = activeProvider(epoch) else { return }
        telemetryHook?("flush_requested")

        let client = OpenAIChatClient(baseURL: config.baseURL, apiKey: key, urlSession: urlSession)

        let user = SuggestionPrompts.renderTranscript(snapshot)
        let availableTools = await mcpHost?.meetingTools ?? []
        guard active(epoch) else { return }
        let bridge = MCPToolBridge(tools: availableTools)
        let feedbackDigest = await feedbackStore?.acceptedSuggestionDigest(limit: feedbackDigestLimit)
        if let feedbackDigest, !feedbackDigest.isEmpty {
            telemetryHook?("feedback_digest:\(feedbackDigest.accepted.count)")
        }
        let systemPrompt = SuggestionPrompts.liveSuggestionSystem
            + SuggestionPrompts.toolsAddendum(toolCount: bridge.entries.count)
            + SuggestionPrompts.contextAddendum(context)
            + SuggestionPrompts.feedbackAddendum(feedbackDigest)

        var messages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt],
            ["role": "user",   "content": user],
        ]

        var finalText = ""
        var lastResponse: OpenAIChatResponse?
        var iterationsUsed = 0
        var capped = false
        let host = mcpHost

        let modelLower = config.model.lowercased()
        let isGPT5Plus = config.providerID == .openai
            && (modelLower.hasPrefix("gpt-5") || modelLower.hasPrefix("o1") || modelLower.hasPrefix("o3") || modelLower.hasPrefix("o4"))
        let isOpenRouter = config.providerID == .openrouter

        loop: for iteration in 0..<maxToolIterations {
            iterationsUsed = iteration + 1
            var body = OpenAIChatClient.requestBody(model: config.model, messages: messages, maxTokens: maxTokens)
            // OpenAI gpt-5+/o-series reject non-default temperature. Everyone else takes it.
            if !isGPT5Plus {
                body["temperature"] = temperature
            }
            if !bridge.isEmpty {
                body["tools"] = bridge.toolsPayload()
                body["tool_choice"] = (iteration == maxToolIterations - 1) ? "none" : "auto"
            }
            // gpt-5+ on /v1/chat/completions cannot combine reasoning_effort with function tools
            // (returns 400 — OpenAI requires /v1/responses for that combination).
            if isGPT5Plus && bridge.isEmpty {
                body["reasoning_effort"] = reasoningEffort
            }
            if isOpenRouter {
                body["reasoning"] = ["effort": reasoningEffort]
            }

            guard active(epoch) else { return }
            let response: OpenAIChatResponse
            do {
                response = try await client.chatCompletion(body: body)
            } catch {
                guard active(epoch) else { return }
                let issue = (error as? OpenAIChatClientError)?.telemetry ?? "error:request"
                telemetryHook?(issue)
                log.error("LLM suggestion failed: \(issue, privacy: .public)")
                return
            }

            guard active(epoch) else { return }
            lastResponse = response
            guard let choice = response.choices.first else {
                telemetryHook?("no_choices")
                return
            }
            let toolCalls = choice.message.tool_calls ?? []

            var assistantMsg: [String: Any] = ["role": "assistant"]
            if let c = choice.message.content { assistantMsg["content"] = c }
            if !toolCalls.isEmpty {
                assistantMsg["tool_calls"] = toolCalls.map { call -> [String: Any] in
                    [
                        "id": call.id,
                        "type": call.type ?? "function",
                        "function": ["name": call.function.name, "arguments": call.function.arguments],
                    ]
                }
            }
            messages.append(assistantMsg)

            if toolCalls.isEmpty {
                finalText = choice.message.content ?? ""
                break loop
            }

            guard let host else {
                telemetryHook?("tool_call_without_host")
                return
            }

            for call in toolCalls {
                guard active(epoch) else { return }
                await executeToolCall(
                    call: call,
                    bridge: bridge,
                    host: host,
                    epoch: epoch,
                    messages: &messages
                )
            }

            if iteration == maxToolIterations - 1 {
                capped = true
            }
        }

        if capped && finalText.isEmpty {
            telemetryHook?("tool_loop_capped:\(maxToolIterations)")
            return
        }

        if iterationsUsed > 1 {
            telemetryHook?("tool_iters:\(iterationsUsed)")
        }

        guard let payload = OpenAIChatClient.decodeObject(Payload.self, from: finalText) else {
            telemetryHook?("parse_failed")
            return
        }
        if payload.skip {
            telemetryHook?("skip:model")
            return
        }

        let title = payload.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let body2 = payload.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty, !body2.isEmpty else {
            telemetryHook?("empty_payload")
            return
        }

        let suggestion = Suggestion(
            origin: .llm,
            title: title,
            body: body2,
            badge: nil,
            primaryURL: nil,
            timestamp: .now,
            reason: payload.reason?.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let published = lock.withLock {
            guard generation == epoch else { return false }
            recentList.insert(suggestion, at: 0)
            if recentList.count > 50 { recentList.removeLast(recentList.count - 50) }
            suggestionBroadcast.send(suggestion)
            return true
        }
        guard published else { return }
        let usage = lastResponse?.usage
        telemetryHook?("emit:\(usage?.prompt_tokens ?? 0)in/\(usage?.completion_tokens ?? 0)out")
    }

    private func executeToolCall(
        call: OpenAIToolCall,
        bridge: MCPToolBridge,
        host: any MCPHostService,
        epoch: Int,
        messages: inout [[String: Any]]
    ) async {
        guard let route = bridge.route(wireName: call.function.name) else {
            telemetryHook?("tool_unknown")
            messages.append([
                "role": "tool",
                "tool_call_id": call.id,
                "content": "ERROR: unknown tool \(call.function.name)",
            ])
            return
        }

        var arguments: [String: MCP.Value]? = nil
        let argsData = call.function.arguments.data(using: .utf8) ?? Data()
        if !argsData.isEmpty {
            do {
                let decoded = try JSONDecoder().decode(MCP.Value.self, from: argsData)
                if case .object(let obj) = decoded {
                    arguments = obj
                } else {
                    arguments = ["value": decoded]
                }
            } catch {
                telemetryHook?("tool_args_invalid:\(route.server)/\(route.tool)")
                messages.append([
                    "role": "tool",
                    "tool_call_id": call.id,
                    "content": "ERROR: failed to parse tool arguments JSON",
                ])
                return
            }
        }

        guard active(epoch) else { return }
        telemetryHook?("tool_call:\(route.server)/\(route.tool)")

        let resultText: String
        let isError: Bool
        let latency: Int
        let started = Date()
        do {
            let result = try await host.callDuringMeeting(server: route.server, tool: route.tool, arguments: arguments)
            resultText = result.textContent
            isError = result.isError
            latency = result.latencyMS
            if let deliver = lock.withLock({ generation == epoch ? onMeetingLinks : nil }) {
                let links = result.meetingLinks(server: route.server, tool: route.tool)
                if !links.isEmpty, active(epoch) { await deliver(links) }
            }
        } catch {
            resultText = "Tool call failed"
            isError = true
            latency = Int(Date().timeIntervalSince(started) * 1000)
        }

        guard active(epoch) else { return }
        let truncated = resultText.count > toolResultCharCap
            ? String(resultText.prefix(toolResultCharCap)) + "\n…[truncated \(resultText.count - toolResultCharCap) chars]"
            : resultText

        telemetryHook?(isError
            ? "tool_err:\(route.server)/\(route.tool):\(latency)ms"
            : "tool_ok:\(route.server)/\(route.tool):\(latency)ms")

        messages.append([
            "role": "tool",
            "tool_call_id": call.id,
            "content": (isError ? "[error] " : "") + truncated,
        ])
    }

    private struct Payload: Decodable {
        let skip: Bool
        let title: String?
        let body: String?
        let reason: String?

        enum CodingKeys: String, CodingKey { case skip, title, body, reason }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.skip = (try? c.decodeIfPresent(Bool.self, forKey: .skip)) ?? false
            self.title = try? c.decodeIfPresent(String.self, forKey: .title)
            self.body = try? c.decodeIfPresent(String.self, forKey: .body)
            self.reason = try? c.decodeIfPresent(String.self, forKey: .reason)
        }
    }
}
