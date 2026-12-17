import Foundation

public enum TTSProviderID: String, Sendable, Codable, CaseIterable, Identifiable {
    case stub
    case openai

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stub:   return "Stub"
        case .openai: return "OpenAI"
        }
    }

    public var defaultBaseURL: URL? {
        switch self {
        case .stub:   return nil
        case .openai: return URL(string: "https://api.openai.com/v1")
        }
    }

    public var defaultModel: String {
        switch self {
        case .stub:   return ""
        case .openai: return "tts-1"
        }
    }
}

public struct TTSConfig: Sendable, Equatable, Codable {
    public var providerID: TTSProviderID
    public var baseURL: URL?
    public var model: String

    public init(providerID: TTSProviderID, baseURL: URL?, model: String) {
        self.providerID = providerID
        self.baseURL = baseURL
        self.model = model
    }

    public static let `default` = TTSConfig(
        providerID: .openai,
        baseURL: URL(string: "https://api.openai.com/v1"),
        model: "tts-1"
    )
}
