import Foundation
import TocaiaCore

struct MeetingCredentials {
    let speech: OpenAICredentials
    let chat: LLMCredentials
    let config: LLMConfigStore

    init(
        saved: ConfigFileStore.Config,
        options: ChatOptions,
        keyEnv: String? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws {
        let resolver = APIKeyResolver(saved: saved, environment: environment)
        speech = .inMemory(rawKey: try resolver.speechKey())
        let resolved = try options.resolve(saved: saved, keyEnv: keyEnv, environment: environment)
        chat = .inMemory(rawKey: resolved.key)
        let llm = resolved.config
        config = LLMConfigStore(store: .inMemory(.init(
            llm: .init(providerID: llm.providerID, baseURL: llm.baseURL, model: llm.model)
        )))
    }
}
