import Foundation

public struct MatrixJSONLEvents: Sendable {
    public var lifecycle: [MeetingEvent.MeetingLifecycle]
    public var transcripts: [MeetingEvent.TranscriptEventPayload]
    public var suggestions: [MeetingEvent.SuggestionEventPayload]
    public var errors: [MeetingEvent.MeetingErrorPayload]
    public var malformedLines: Int
    fileprivate var firstCardLifecycleIndex: Int?

    public init(
        lifecycle: [MeetingEvent.MeetingLifecycle] = [],
        transcripts: [MeetingEvent.TranscriptEventPayload] = [],
        suggestions: [MeetingEvent.SuggestionEventPayload] = [],
        errors: [MeetingEvent.MeetingErrorPayload] = [],
        malformedLines: Int = 0
    ) {
        self.lifecycle = lifecycle
        self.transcripts = transcripts
        self.suggestions = suggestions
        self.errors = errors
        self.malformedLines = malformedLines
    }
}

public enum MatrixJSONLParser {
    public static func parse(_ data: Data) -> MatrixJSONLEvents {
        guard let text = String(data: data, encoding: .utf8) else {
            return MatrixJSONLEvents(malformedLines: 1)
        }
        return parse(text)
    }

    public static func parse(_ text: String) -> MatrixJSONLEvents {
        var events = MatrixJSONLEvents()
        let decoder = JSONDecoder()
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(raw).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            do {
                let env = try decoder.decode(MeetingEventEnvelope.self, from: Data(line.utf8))
                switch (env.type, env.lifecycle, env.transcript, env.suggestion, env.error) {
                case ("lifecycle", let payload?, nil, nil, nil):
                    events.lifecycle.append(payload)
                case ("transcript", nil, let payload?, nil, nil):
                    events.transcripts.append(payload)
                case ("suggestion", nil, nil, let payload?, nil):
                    if events.suggestions.isEmpty { events.firstCardLifecycleIndex = events.lifecycle.count }
                    events.suggestions.append(payload)
                case ("error", nil, nil, nil, let payload?):
                    events.errors.append(payload)
                default:
                    events.malformedLines += 1
                }
            } catch {
                events.malformedLines += 1
            }
        }
        return events
    }

    public static func loadFile(at url: URL) throws -> MatrixJSONLEvents {
        let data = try Data(contentsOf: url)
        return parse(data)
    }
}

extension MatrixJSONLEvents {
    var playbackFailure: String? {
        if malformedLines > 0 { return "Malformed event log (\(malformedLines) invalid lines)" }
        let phases = lifecycle.map(\.kind).filter { ["listening", "audio_eof", "stopped"].contains($0) }
        guard phases == ["listening", "audio_eof", "stopped"] else {
            return "Missing or incomplete meeting lifecycle"
        }
        var lastBySpeaker = [String: Bool]()
        for segment in transcripts where !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lastBySpeaker[segment.speaker] = segment.isFinal
        }
        guard lastBySpeaker.values.contains(true) else { return "No final transcription received" }
        guard !lastBySpeaker.values.contains(false) else { return "Transcription ended with unfinished speech" }
        return nil
    }

    var finalTranscript: String {
        transcripts.lazy.filter(\.isFinal).map(\.text).joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    func isAfterFirstCard(lifecycleIndex: Int) -> Bool {
        guard let first = suggestions.first else { return false }
        if let firstCardLifecycleIndex { return lifecycleIndex >= firstCardLifecycleIndex }
        return lifecycle[lifecycleIndex].elapsedSeconds > first.elapsedSeconds
    }

    public func firstLifecycle(detailStartingWith prefix: String) -> MeetingEvent.MeetingLifecycle? {
        lifecycle.first { ($0.detail ?? "").hasPrefix(prefix) }
    }

    public func allLifecycle(detailStartingWith prefix: String) -> [MeetingEvent.MeetingLifecycle] {
        lifecycle.filter { ($0.detail ?? "").hasPrefix(prefix) }
    }

    public func firstFinalTranscriptElapsed() -> Double? {
        transcripts.first(where: { $0.isFinal })?.elapsedSeconds
    }

    public func firstSuggestion() -> MeetingEvent.SuggestionEventPayload? { suggestions.first }
}
