import Foundation

public enum MeetingEvent: Sendable, Codable {
    case lifecycle(MeetingLifecycle)
    case transcript(TranscriptEventPayload)
    case suggestion(SuggestionEventPayload)
    case error(MeetingErrorPayload)

    static func isFailureTelemetry(_ detail: String) -> Bool {
        let prefixes = [
            "error:", "http_", "transport:", "rate_limited:", "llm_key_missing",
            "no_choices", "empty_payload", "tool_call_without_host", "tool_loop_capped:"
        ]
        return prefixes.contains { detail.hasPrefix($0) }
    }

    public struct MeetingLifecycle: Sendable, Codable {
        public let kind: String
        public let elapsedSeconds: Double
        public let detail: String?
        public init(kind: String, elapsedSeconds: Double, detail: String? = nil) {
            self.kind = kind
            self.elapsedSeconds = elapsedSeconds
            self.detail = detail
        }
    }

    public struct TranscriptEventPayload: Sendable, Codable {
        public let speaker: String
        public let text: String
        public let elapsedSeconds: Double
        public let isFinal: Bool
        public init(speaker: String, text: String, elapsedSeconds: Double, isFinal: Bool) {
            self.speaker = speaker
            self.text = text
            self.elapsedSeconds = elapsedSeconds
            self.isFinal = isFinal
        }
    }

    public struct SuggestionEventPayload: Sendable, Codable {
        public let title: String
        public let body: String
        public let reason: String?
        public let badge: String?
        public let elapsedSeconds: Double
        public init(title: String, body: String, reason: String? = nil, badge: String? = nil, elapsedSeconds: Double) {
            self.title = title
            self.body = body
            self.reason = reason
            self.badge = badge
            self.elapsedSeconds = elapsedSeconds
        }
    }

    public struct MeetingErrorPayload: Sendable, Codable {
        public let phase: String
        public let message: String
        public let elapsedSeconds: Double
        public init(phase: String, message: String, elapsedSeconds: Double) {
            self.phase = phase
            self.message = message
            self.elapsedSeconds = elapsedSeconds
        }
    }

    public var jsonl: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let envelope = MeetingEventEnvelope(event: self)
        if let data = try? encoder.encode(envelope), let text = String(data: data, encoding: .utf8) {
            return text
        }
        return "{\"type\":\"encode_error\"}"
    }
}

struct MeetingEventEnvelope: Codable {
    let type: String
    let lifecycle: MeetingEvent.MeetingLifecycle?
    let transcript: MeetingEvent.TranscriptEventPayload?
    let suggestion: MeetingEvent.SuggestionEventPayload?
    let error: MeetingEvent.MeetingErrorPayload?

    init(event: MeetingEvent) {
        switch event {
        case .lifecycle(let payload):
            self.type = "lifecycle"
            self.lifecycle = payload
            self.transcript = nil
            self.suggestion = nil
            self.error = nil
        case .transcript(let payload):
            self.type = "transcript"
            self.lifecycle = nil
            self.transcript = payload
            self.suggestion = nil
            self.error = nil
        case .suggestion(let payload):
            self.type = "suggestion"
            self.lifecycle = nil
            self.transcript = nil
            self.suggestion = payload
            self.error = nil
        case .error(let payload):
            self.type = "error"
            self.lifecycle = nil
            self.transcript = nil
            self.suggestion = nil
            self.error = payload
        }
    }
}
