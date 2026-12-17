import Foundation

public struct ScenarioReport: Sendable, Codable {
    public struct CapturedSuggestion: Sendable, Codable {
        public let title: String
        public let body: String
        public let reason: String?
        public let elapsedSeconds: Double
    }

    public struct CapturedTranscript: Sendable, Codable {
        public let speaker: String
        public let text: String
        public let elapsedSeconds: Double
        public let isFinal: Bool
    }

    public struct ExpectationResult: Sendable, Codable {
        public let kind: String
        public let needle: String
        public let satisfied: Bool
        public let evidence: String?
    }

    public let scenarioID: String
    public let language: String
    public let provider: String
    public let model: String
    public let llmMode: String
    public let audioCached: Bool
    public let audioPath: String?
    public let durationSeconds: Double
    public let transcript: [CapturedTranscript]
    public let suggestions: [CapturedSuggestion]
    public let expectations: [ExpectationResult]
    public let satisfied: Bool
    public let summary: String
    public let generatedAtISO8601: String

    public var encoded: Data {
        get throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(self)
        }
    }
}
