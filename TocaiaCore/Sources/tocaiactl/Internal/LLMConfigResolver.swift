import ArgumentParser
import Foundation
import TocaiaCore

enum LLMConfigResolver {
    static func resolve(
        providerFlag: LLMProviderID?,
        baseURLFlag: String?,
        modelFlag: String?,
        saved: ConfigFileStore.Config.LLM,
        environment: [String: String]
    ) throws -> LLMConfig {
        let provider = providerFlag ?? saved.providerID
        let sameProvider = provider == saved.providerID
        let rawURL = baseURLFlag
            ?? environment[EnvKey.llmBaseURL]?.nonEmpty
            ?? (sameProvider ? saved.baseURL.absoluteString.nonEmpty : nil)
            ?? provider.defaultBaseURL?.absoluteString
        guard let rawURL, let url = URL(string: rawURL), LLMCredentials.isValidBaseURL(url) else {
            throw ValidationError("Provide a valid HTTP(S) chat base URL without credentials, query, or fragment.")
        }
        let model = modelFlag?.nonEmpty
            ?? environment[EnvKey.llmModel]?.nonEmpty
            ?? (sameProvider ? saved.model.nonEmpty : nil)
            ?? provider.defaultModel
        guard !model.isEmpty else {
            throw ValidationError("Provide --model or TOCAIA_LLM_MODEL for \(provider.rawValue).")
        }
        return LLMConfig(providerID: provider, baseURL: url, model: model)
    }
}
