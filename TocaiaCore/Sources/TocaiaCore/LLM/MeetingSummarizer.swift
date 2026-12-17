import Foundation
import os

public actor MeetingSummarizer {
    private let credentials: LLMCredentials
    private let configStore: LLMConfigStore
    private let urlSession: URLSession
    private let log = Logger(subsystem: "app.tocaia.Tocaia", category: "llm.summary")

    public init(
        credentials: LLMCredentials,
        configStore: LLMConfigStore,
        urlSession: URLSession = .shared
    ) {
        self.credentials = credentials
        self.configStore = configStore
        self.urlSession = urlSession
    }

    public struct Summary: Sendable {
        public let contextBrief: String?
        public let decisions: [Decision]
        public let actionItems: [ActionItem]
        public let isComplete: Bool

        public init(
            contextBrief: String?,
            decisions: [Decision],
            actionItems: [ActionItem],
            isComplete: Bool = true
        ) {
            self.contextBrief = contextBrief
            self.decisions = decisions
            self.actionItems = actionItems
            self.isComplete = isComplete
        }
    }

    public func summarize(transcript: [TranscriptSegment], inputContext: String? = nil) async -> Summary? {
        guard !Task.isCancelled else { return nil }
        let finals = transcript.filter(\.hasFinalText)
        guard !finals.isEmpty else { return nil }

        let config = configStore.current
        guard let key = credentials.currentKey(for: config.baseURL), key.contains(where: { !$0.isWhitespace }) else {
            log.notice("Summary requires a configured provider.")
            return nil
        }
        let client = OpenAIChatClient(baseURL: config.baseURL, apiKey: key, urlSession: urlSession)
        let systemPrompt = SuggestionPrompts.summarySystem
            + SuggestionPrompts.contextAddendum(inputContext)
        let batches = Self.transcriptBatches(finals)
        var completed = 0
        var briefs: [String] = []
        var decisions: [Decision] = []
        var actions: [ActionItem] = []
        for batch in batches {
            guard !Task.isCancelled else { return nil }
            guard configStore.current == config, credentials.currentKey(for: config.baseURL) == key else { break }
            let body = OpenAIChatClient.requestBody(model: config.model, messages: [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": batch],
            ], maxTokens: 1_500)
            do {
                let response = try await client.chatCompletion(body: body)
                guard !Task.isCancelled else { return nil }
                guard let summary = parse(OpenAIChatClient.firstText(response)) else { continue }
                completed += 1
                if let brief = summary.contextBrief, !briefs.contains(brief) {
                    briefs.append(brief)
                }
                for decision in summary.decisions where !decisions.contains(where: { $0.text == decision.text }) {
                    decisions.append(decision)
                }
                for action in summary.actionItems {
                    let duplicate = actions.contains {
                        $0.text == action.text && $0.assignee == action.assignee && $0.dueDate == action.dueDate
                    }
                    if !duplicate { actions.append(action) }
                }
            } catch is CancellationError {
                return nil
            } catch {
                guard !Task.isCancelled else { return nil }
                let issue = (error as? OpenAIChatClientError)?.telemetry ?? "error:request"
                log.error("Summary batch failed: \(issue, privacy: .public)")
            }
        }
        guard !Task.isCancelled, completed > 0 else { return nil }
        return Summary(
            contextBrief: briefs.isEmpty ? nil : briefs.joined(separator: "\n"),
            decisions: decisions,
            actionItems: actions,
            isComplete: completed == batches.count
        )
    }

    static func transcriptBatches(_ segments: [TranscriptSegment]) -> [String] {
        let byteLimit = 24_000
        var batches: [String] = []
        var current = ""
        for segment in segments {
            let line = SuggestionPrompts.renderTranscript([segment])
            if !current.isEmpty, current.utf8.count + 1 + line.utf8.count > byteLimit {
                batches.append(current)
                current = ""
            }
            if !current.isEmpty { current.append("\n") }
            if line.utf8.count <= byteLimit {
                current += line
            } else {
                for scalar in line.unicodeScalars {
                    if current.utf8.count + scalar.utf8.count > byteLimit {
                        batches.append(current)
                        current = ""
                    }
                    current.unicodeScalars.append(scalar)
                }
            }
        }
        if !current.isEmpty { batches.append(current) }
        return batches
    }

    private func parse(_ raw: String) -> Summary? {
        guard let payload = OpenAIChatClient.decodeObject(Payload.self, from: raw) else {
            log.notice("Invalid summary response.")
            return nil
        }
        let decisions: [Decision] = payload.decisions?
            .compactMap { item in
                let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : Decision(text: trimmed)
            } ?? []
        let actionItems: [ActionItem] = payload.actionItems?
            .compactMap { item in
                let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                let assignee = item.assignee?.trimmingCharacters(in: .whitespacesAndNewlines)
                let due = item.dueDate.flatMap { Self.parseDate($0) }
                return ActionItem(
                    assignee: (assignee?.isEmpty ?? true) ? nil : assignee,
                    text: trimmed,
                    dueDate: due
                )
            } ?? []
        let brief = payload.contextBrief?.trimmingCharacters(in: .whitespacesAndNewlines)
        let explicitlyEmpty = brief == "" && payload.decisions?.isEmpty == true && payload.actionItems?.isEmpty == true
        guard explicitlyEmpty || brief?.isEmpty == false || !decisions.isEmpty || !actionItems.isEmpty else {
            return nil
        }
        return Summary(
            contextBrief: (brief?.isEmpty ?? true) ? nil : brief,
            decisions: decisions,
            actionItems: actionItems
        )
    }

    private static func parseDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: trimmed) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: trimmed) { return date }
        let yMD = DateFormatter()
        yMD.locale = Locale(identifier: "en_US_POSIX")
        yMD.dateFormat = "yyyy-MM-dd"
        return yMD.date(from: trimmed)
    }

    private struct Payload: Decodable {
        let contextBrief: String?
        let decisions: [DecisionPayload]?
        let actionItems: [ActionItemPayload]?

        private enum CodingKeys: String, CodingKey {
            case contextBrief, decisions, actionItems
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            // Providers can spell an explicitly empty brief as null.
            contextBrief = values.contains(.contextBrief)
                ? try values.decodeIfPresent(String.self, forKey: .contextBrief) ?? ""
                : nil
            decisions = try values.decodeIfPresent([DecisionPayload].self, forKey: .decisions)
            actionItems = try values.decodeIfPresent([ActionItemPayload].self, forKey: .actionItems)
        }
    }
    private struct DecisionPayload: Decodable {
        let text: String
    }
    private struct ActionItemPayload: Decodable {
        let assignee: String?
        let text: String
        let dueDate: String?
    }
}
