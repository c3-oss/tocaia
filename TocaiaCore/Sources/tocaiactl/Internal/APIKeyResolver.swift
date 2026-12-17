import ArgumentParser
import Foundation
import TocaiaCore

struct APIKeyResolver {
    let saved: ConfigFileStore.Config
    let environment: [String: String]

    func speechKey(baseURL: URL? = nil, flag: String? = nil) throws -> String {
        if let baseURL {
            guard LLMCredentials.isValidBaseURL(baseURL) else { throw ValidationError("Invalid TTS base URL.") }
            if let key = flag?.nonEmpty { return key }
            guard let stock = TTSProviderID.openai.defaultBaseURL, LLMCredentials.sameOrigin(baseURL, stock) else {
                throw ValidationError("A custom TTS origin requires an explicit --api-key.")
            }
        }
        guard let key = environment[EnvKey.openAIKey]?.nonEmpty ?? saved.credentials.openAIAPIKey?.nonEmpty else {
            throw ValidationError("Speech requires TOCAIA_OPENAI_API_KEY or a saved OpenAI key.")
        }
        return key
    }

    func chatKey(for config: LLMConfig, flag: String?, keyEnv: String? = nil) throws -> String {
        if let key = flag?.nonEmpty { return key }
        let provider = config.providerID
        let url = config.baseURL
        let stock = provider.defaultBaseURL.map { LLMCredentials.sameOrigin(url, $0) } ?? false
        let genericURL = environment[EnvKey.llmBaseURL]?.nonEmpty ?? saved.llm.baseURL.absoluteString
        let genericMatches = URL(string: genericURL).map { LLMCredentials.sameOrigin(url, $0) } == true

        if let name = keyEnv?.nonEmpty {
            if let owner = LLMProviderID.allCases.first(where: { $0.apiKeyEnv == name }) {
                guard provider == owner && stock else {
                    throw ValidationError("The selected provider key belongs to a different origin.")
                }
            } else if name == EnvKey.llmKey {
                guard genericMatches else { throw ValidationError("The generic chat key belongs to a different origin.") }
            } else {
                guard name.hasPrefix("TOCAIA_CUSTOM_"), name.hasSuffix("_API_KEY"),
                      name.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber || $0 == "_") }) else {
                    throw ValidationError("Use a provider key variable or a dedicated TOCAIA_CUSTOM_<NAME>_API_KEY.")
                }
                let baseName = String(name.dropLast("API_KEY".count)) + "BASE_URL"
                let origin = environment[baseName]?.nonEmpty ?? genericURL
                guard let custom = URL(string: origin), LLMCredentials.sameOrigin(url, custom) else {
                    throw ValidationError("Pair the custom chat key with its matching \(baseName).")
                }
            }
            if let value = environment[name]?.nonEmpty { return value }
        }
        if stock, let name = provider.apiKeyEnv, let key = environment[name]?.nonEmpty {
            return key
        }
        if genericMatches, let key = environment[EnvKey.llmKey]?.nonEmpty { return key }
        if stock, provider == .openai, let key = saved.credentials.openAIAPIKey?.nonEmpty { return key }
        if let key = saved.llmKey(for: url)?.nonEmpty { return key }
        throw ValidationError("No chat key for \(provider.rawValue) at the selected origin. Supply a matching provider key or an explicit chat key.")
    }
}

func resolveSpeechKey(baseURL: URL, flag: String?) throws -> String {
    try APIKeyResolver(saved: ConfigFileStore.shared.current, environment: ProcessInfo.processInfo.environment)
        .speechKey(baseURL: baseURL, flag: flag)
}
