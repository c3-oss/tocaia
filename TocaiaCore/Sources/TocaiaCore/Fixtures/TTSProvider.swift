import Foundation

public struct TTSRequest: Sendable {
    public let text: String
    public let voice: String
    public let language: String
    public let speakerName: String

    public init(text: String, voice: String, language: String, speakerName: String) {
        self.text = text
        self.voice = voice
        self.language = language
        self.speakerName = speakerName
    }
}

public struct TTSResult: Sendable {
    public let pcm: Data
    public let sampleRate: Int
    public let channels: Int

    public init(pcm: Data, sampleRate: Int = 24_000, channels: Int = 1) {
        self.pcm = pcm
        self.sampleRate = sampleRate
        self.channels = channels
    }
}

public protocol TTSProvider: Sendable {
    var id: String { get }
    var model: String { get }
    func synthesize(_ request: TTSRequest) async throws -> TTSResult
}

public enum TTSProviderError: Error, CustomStringConvertible {
    case missingKey
    case http(status: Int, body: String)
    case unsupportedFormat(String)
    case transport(String)

    public var description: String {
        switch self {
        case .missingKey:                  return "TTS provider API key missing"
        case .http(let s, let b):          return "HTTP \(s): \(b)"
        case .unsupportedFormat(let f):    return "unsupported audio format: \(f)"
        case .transport(let m):            return "transport error: \(m)"
        }
    }
}
