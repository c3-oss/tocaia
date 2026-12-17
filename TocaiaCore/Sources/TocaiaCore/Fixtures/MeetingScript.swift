import Foundation

public struct MeetingScript: Sendable, Codable, Equatable {
    public struct Participant: Sendable, Codable, Equatable {
        public let name: String
        public let role: String?
        public let voice: String?

        public init(name: String, role: String? = nil, voice: String? = nil) {
            self.name = name
            self.role = role
            self.voice = voice
        }
    }

    public struct Turn: Sendable, Codable, Equatable {
        public let speaker: String
        public let text: String
        public let pauseAfterSeconds: Double?

        public init(speaker: String, text: String, pauseAfterSeconds: Double? = nil) {
            self.speaker = speaker
            self.text = text
            self.pauseAfterSeconds = pauseAfterSeconds
        }
    }

    public let id: String
    public let language: String
    public let topic: String?
    public let participants: [Participant]
    public let turns: [Turn]
    public let targetDurationSeconds: Double?
    public let seed: UInt64?

    public init(
        id: String,
        language: String,
        topic: String? = nil,
        participants: [Participant],
        turns: [Turn],
        targetDurationSeconds: Double? = nil,
        seed: UInt64? = nil
    ) {
        self.id = id
        self.language = language
        self.topic = topic
        self.participants = participants
        self.turns = turns
        self.targetDurationSeconds = targetDurationSeconds
        self.seed = seed
    }

    public func validated() throws -> MeetingScript {
        let names = Set(participants.map(\.name))
        for turn in turns where !names.contains(turn.speaker) {
            throw MeetingScriptError.unknownSpeaker(turn.speaker)
        }
        if id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw MeetingScriptError.missingID
        }
        guard FixtureGenerator.isValidID(id) else {
            throw MeetingScriptError.invalidID
        }
        guard !turns.isEmpty else { throw MeetingScriptError.noTurns }
        if language.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw MeetingScriptError.missingLanguage
        }
        return self
    }
}

public enum MeetingScriptError: Error, CustomStringConvertible, Equatable {
    case unknownSpeaker(String)
    case missingID
    case invalidID
    case noTurns
    case outputCollision
    case missingLanguage
    case decodeFailed(String)

    public var description: String {
        switch self {
        case .unknownSpeaker(let name): return "turn references unknown speaker '\(name)'"
        case .missingID:                return "script id is required"
        case .invalidID:                return "script id must be a single filename component"
        case .noTurns:                  return "script requires at least one turn"
        case .outputCollision:          return "output path would overwrite the source file"
        case .missingLanguage:          return "script language is required"
        case .decodeFailed(let msg):    return "failed to decode meeting script: \(msg)"
        }
    }
}

public enum MeetingScriptIO {
    public static func decode(_ data: Data) throws -> MeetingScript {
        let decoder = JSONDecoder()
        do {
            let script = try decoder.decode(MeetingScript.self, from: data)
            return try script.validated()
        } catch let err as MeetingScriptError {
            throw err
        } catch {
            throw MeetingScriptError.decodeFailed(String(describing: error))
        }
    }

    public static func encode(_ script: MeetingScript) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(script)
    }
}
