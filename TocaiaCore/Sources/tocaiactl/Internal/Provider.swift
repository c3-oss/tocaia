import ArgumentParser
import Foundation
import TocaiaCore

extension LLMProviderID: ExpressibleByArgument {
    var apiKeyEnv: String? {
        switch self {
        case .openai:     return EnvKey.openAIKey
        case .openrouter: return "TOCAIA_OPENROUTER_API_KEY"
        case .xai:        return "TOCAIA_XAI_API_KEY"
        case .custom:     return nil
        }
    }
}

struct ChatOptions: ParsableArguments {
    @Option(name: .long, help: "Chat provider (openai|openrouter|xai|custom).")
    var provider: LLMProviderID?

    @Option(name: .long, help: "Chat API key for the selected endpoint.")
    var apiKey: String?

    @Option(name: .long, help: "Override the chat base URL.")
    var baseURL: String?

    @Option(name: .long, help: "Override the chat model.")
    var model: String?

    func resolve(
        saved: ConfigFileStore.Config = ConfigFileStore.shared.current,
        keyEnv: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> (config: LLMConfig, key: String) {
        let config = try LLMConfigResolver.resolve(
            providerFlag: provider, baseURLFlag: baseURL, modelFlag: model,
            saved: saved.llm, environment: environment
        )
        let resolver = APIKeyResolver(saved: saved, environment: environment)
        return (config, try resolver.chatKey(for: config, flag: apiKey, keyEnv: keyEnv))
    }
}

enum CLICompletionError: Error, Equatable, CustomStringConvertible {
    case empty
    case incomplete

    var description: String {
        switch self {
        case .empty: return "The provider returned no final text."
        case .incomplete: return "The provider requested a tool with no remaining turn for a final answer."
        }
    }
}

extension OpenAIChatResponse {
    func requireFinalText() throws -> String {
        guard let message = choices.first?.message else { throw CLICompletionError.empty }
        guard message.tool_calls?.isEmpty != false else { throw CLICompletionError.incomplete }
        guard let content = message.content, content.nonEmpty != nil else { throw CLICompletionError.empty }
        return content
    }
}
