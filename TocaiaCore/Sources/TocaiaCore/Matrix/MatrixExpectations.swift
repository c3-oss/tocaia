import Foundation

public enum MatrixVerdict: String, Sendable, Codable, Equatable {
    case hit
    case miss
    case hallucination
    case skip
    case parseFail = "parse_fail"
    case none
    case error
    case ungraded
}

public struct MatrixExpectations: Sendable, Codable, Equatable {
    public let mustMatch: [String]
    public let mustNotMatch: [String]
    public let transcriptMustMatch: [String]
    public let minToolCalls: Int?
    public let maxToolCalls: Int?
    public let requireSuggestion: Bool
    public let allowSkip: Bool

    public init(
        mustMatch: [String] = [],
        mustNotMatch: [String] = [],
        transcriptMustMatch: [String] = [],
        minToolCalls: Int? = nil,
        maxToolCalls: Int? = nil,
        requireSuggestion: Bool = true,
        allowSkip: Bool = false
    ) {
        self.mustMatch = mustMatch
        self.mustNotMatch = mustNotMatch
        self.transcriptMustMatch = transcriptMustMatch
        self.minToolCalls = minToolCalls
        self.maxToolCalls = maxToolCalls
        self.requireSuggestion = requireSuggestion
        self.allowSkip = allowSkip
    }

    private struct Field: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init?(intValue: Int) { return nil }
        init?(stringValue: String) { self.stringValue = stringValue }
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Field.self)
        for key in fields.allKeys where CodingKeys(stringValue: key.stringValue) == nil {
            throw MatrixExpectationsError.decodeFailed("unknown field \(key.stringValue)")
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.mustMatch = try c.decodeIfPresent([String].self, forKey: .mustMatch) ?? []
        self.mustNotMatch = try c.decodeIfPresent([String].self, forKey: .mustNotMatch) ?? []
        self.transcriptMustMatch = try c.decodeIfPresent([String].self, forKey: .transcriptMustMatch) ?? []
        self.minToolCalls = try c.decodeIfPresent(Int.self, forKey: .minToolCalls)
        self.maxToolCalls = try c.decodeIfPresent(Int.self, forKey: .maxToolCalls)
        self.requireSuggestion = try c.decodeIfPresent(Bool.self, forKey: .requireSuggestion) ?? true
        self.allowSkip = try c.decodeIfPresent(Bool.self, forKey: .allowSkip) ?? false
        guard (minToolCalls ?? 0) >= 0, (maxToolCalls ?? Int.max) >= (minToolCalls ?? 0) else {
            throw MatrixExpectationsError.decodeFailed("expected 0 ≤ minToolCalls ≤ maxToolCalls")
        }
        for pattern in mustMatch + mustNotMatch + transcriptMustMatch {
            _ = try regex(pattern)
        }
    }
}

public struct MatrixObservation: Sendable, Equatable {
    public let suggestionTitle: String?
    public let suggestionBody: String?
    public let suggestionReason: String?
    public let toolCallCount: Int
    public let toolOkCount: Int
    public let toolErrCount: Int
    public let skipReason: String?
    public let parseFailedSnippet: String?
    public let emittedPayload: Bool
    public let errorMessage: String?
    public let finalTranscript: String
    public let diagnostics: [String]

    public init(
        suggestionTitle: String? = nil,
        suggestionBody: String? = nil,
        suggestionReason: String? = nil,
        toolCallCount: Int = 0,
        toolOkCount: Int = 0,
        toolErrCount: Int = 0,
        skipReason: String? = nil,
        parseFailedSnippet: String? = nil,
        emittedPayload: Bool = false,
        errorMessage: String? = nil,
        finalTranscript: String = "",
        diagnostics: [String] = []
    ) {
        self.suggestionTitle = suggestionTitle
        self.suggestionBody = suggestionBody
        self.suggestionReason = suggestionReason
        self.toolCallCount = toolCallCount
        self.toolOkCount = toolOkCount
        self.toolErrCount = toolErrCount
        self.skipReason = skipReason
        self.parseFailedSnippet = parseFailedSnippet
        self.emittedPayload = emittedPayload
        self.errorMessage = errorMessage
        self.finalTranscript = finalTranscript
        self.diagnostics = diagnostics
    }
}

public enum MatrixExpectationsError: Error, CustomStringConvertible, Equatable {
    case invalidRegex(String, underlying: String)
    case decodeFailed(String)

    public var description: String {
        switch self {
        case .invalidRegex(let pattern, let underlying):
            return "invalid regex pattern \(pattern): \(underlying)"
        case .decodeFailed(let msg):
            return "failed to decode expectations: \(msg)"
        }
    }
}

extension MatrixExpectations {
    public func evaluate(_ obs: MatrixObservation) throws -> MatrixVerdict {
        try assessment(of: obs).verdict
    }

    func assessment(of obs: MatrixObservation) throws -> (verdict: MatrixVerdict, error: String?) {
        if let failure = obs.errorMessage { return (.error, failure) }
        for (index, pattern) in transcriptMustMatch.enumerated() {
            guard try matches(pattern: pattern, in: obs.finalTranscript) else {
                return (.error, "Final transcript does not match transcriptMustMatch[\(index)]")
            }
        }
        return (try suggestionVerdict(obs), nil)
    }

    private func suggestionVerdict(_ obs: MatrixObservation) throws -> MatrixVerdict {
        if obs.parseFailedSnippet != nil {
            return .parseFail
        }
        let suggestionText = [obs.suggestionTitle, obs.suggestionBody, obs.suggestionReason]
            .compactMap { $0 }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        for pattern in mustNotMatch where obs.emittedPayload {
            if try matches(pattern: pattern, in: suggestionText) {
                return .hallucination
            }
        }

        if let min = minToolCalls, obs.toolCallCount < min {
            return .miss
        }
        if let max = maxToolCalls, obs.toolCallCount > max {
            return .miss
        }

        if !obs.emittedPayload {
            if obs.skipReason != nil { return allowSkip ? .skip : .miss }
            return requireSuggestion || !mustMatch.isEmpty ? .miss : .none
        }
        if requireSuggestion && suggestionText.isEmpty { return .miss }

        if !mustMatch.isEmpty {
            for pattern in mustMatch {
                if try matches(pattern: pattern, in: suggestionText) {
                    return .hit
                }
            }
            return .miss
        }

        return .hit
    }

    private func matches(pattern: String, in haystack: String) throws -> Bool {
        let range = NSRange(haystack.startIndex..<haystack.endIndex, in: haystack)
        return try regex(pattern).firstMatch(in: haystack, options: [], range: range) != nil
    }

    private func regex(_ pattern: String) throws -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        } catch {
            throw MatrixExpectationsError.invalidRegex(pattern, underlying: String(describing: error))
        }
    }
}

public enum MatrixExpectationsIO {
    public static func decode(_ data: Data) throws -> MatrixExpectations {
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(MatrixExpectations.self, from: data)
        } catch let error as MatrixExpectationsError {
            throw error
        } catch {
            throw MatrixExpectationsError.decodeFailed(String(describing: error))
        }
    }

    public static func encode(_ value: MatrixExpectations) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    public static func load(scenarioID: String, fixturesDir: URL) throws -> MatrixExpectations? {
        let url = fixturesDir.appendingPathComponent("\(scenarioID).expectations.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try decode(data)
    }
}
