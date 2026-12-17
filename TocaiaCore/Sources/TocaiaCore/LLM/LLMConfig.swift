import Foundation

public enum LLMProviderID: String, Sendable, Codable, CaseIterable, Identifiable {
    case openai
    case openrouter
    case xai
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openai:     return "OpenAI"
        case .openrouter: return "OpenRouter"
        case .xai:        return "xAI"
        case .custom:     return "Custom"
        }
    }

    public var defaultBaseURL: URL? {
        switch self {
        case .openai:     return URL(string: "https://api.openai.com/v1")
        case .openrouter: return URL(string: "https://openrouter.ai/api/v1")
        case .xai:        return URL(string: "https://api.x.ai/v1")
        case .custom:     return nil
        }
    }

    public var defaultModel: String {
        switch self {
        case .openai:     return "gpt-5.4-mini"
        case .openrouter: return "anthropic/claude-haiku-5.5"
        case .xai:        return "grok-4.7"
        case .custom:     return ""
        }
    }

    public var requiresExplicitBaseURL: Bool {
        defaultBaseURL == nil
    }
}

public struct LLMConfig: Sendable, Equatable, Codable {
    public var providerID: LLMProviderID
    public var baseURL: URL
    public var model: String

    public init(providerID: LLMProviderID, baseURL: URL, model: String) {
        self.providerID = providerID
        self.baseURL = baseURL
        self.model = model
    }

    public static let `default` = LLMConfig(
        providerID: .openai,
        baseURL: LLMProviderID.openai.defaultBaseURL!,
        model: LLMProviderID.openai.defaultModel
    )
}
