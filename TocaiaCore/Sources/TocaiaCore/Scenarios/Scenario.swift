import Foundation

public struct Scenario: Sendable, Codable, Equatable {
    public struct Expectations: Sendable, Codable, Equatable {
        public let transcriptContains: [String]
        public let suggestionsShouldInclude: [String]
        public let minSuggestions: Int?
        public let maxSuggestions: Int?

        public init(
            transcriptContains: [String] = [],
            suggestionsShouldInclude: [String] = [],
            minSuggestions: Int? = nil,
            maxSuggestions: Int? = nil
        ) {
            self.transcriptContains = transcriptContains
            self.suggestionsShouldInclude = suggestionsShouldInclude
            self.minSuggestions = minSuggestions
            self.maxSuggestions = maxSuggestions
        }
    }

    public let id: String
    public let language: String
    public let description: String?
    public let script: MeetingScript
    public let expected: Expectations
    public let stubSuggestionTriggers: [StubSuggestionTrigger]?

    public init(
        id: String,
        language: String,
        description: String? = nil,
        script: MeetingScript,
        expected: Expectations,
        stubSuggestionTriggers: [StubSuggestionTrigger]? = nil
    ) {
        self.id = id
        self.language = language
        self.description = description
        self.script = script
        self.expected = expected
        self.stubSuggestionTriggers = stubSuggestionTriggers
    }

    public func validated() throws -> Scenario {
        let validatedScript = try script.validated()
        if id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ScenarioError.missingID
        }
        guard FixtureGenerator.isValidID(id) else {
            throw ScenarioError.invalidID
        }
        let minimum = expected.minSuggestions ?? 0
        guard minimum >= 0, (expected.maxSuggestions ?? Int.max) >= minimum,
              (expected.transcriptContains + expected.suggestionsShouldInclude).allSatisfy({
                  !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              }) else { throw ScenarioError.invalidExpectations }
        return Scenario(
            id: id,
            language: language,
            description: description,
            script: validatedScript,
            expected: expected,
            stubSuggestionTriggers: stubSuggestionTriggers
        )
    }
}

public struct StubSuggestionTrigger: Sendable, Codable, Equatable {
    public let matches: [String]
    public let title: String
    public let body: String
    public let reason: String?

    public init(matches: [String], title: String, body: String, reason: String? = nil) {
        self.matches = matches
        self.title = title
        self.body = body
        self.reason = reason
    }
}

public enum ScenarioError: Error, CustomStringConvertible, Equatable {
    case missingID
    case invalidID
    case invalidExpectations
    case decodeFailed(String)
    case scriptInvalid(String)

    public var description: String {
        switch self {
        case .invalidExpectations:      return "expected nonempty text and 0 ≤ minSuggestions ≤ maxSuggestions"
        case .invalidID:                return "scenario id must be a single filename component"
        case .missingID:                return "scenario id is required"
        case .decodeFailed(let msg):    return "failed to decode scenario: \(msg)"
        case .scriptInvalid(let msg):   return "embedded script invalid: \(msg)"
        }
    }
}

public enum ScenarioIO {
    public static func decode(_ data: Data) throws -> Scenario {
        let decoder = JSONDecoder()
        do {
            let scenario = try decoder.decode(Scenario.self, from: data)
            return try scenario.validated()
        } catch let err as ScenarioError {
            throw err
        } catch let err as MeetingScriptError {
            throw ScenarioError.scriptInvalid(String(describing: err))
        } catch {
            throw ScenarioError.decodeFailed(String(describing: error))
        }
    }

    public static func encode(_ scenario: Scenario) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(scenario)
    }
}
