import ArgumentParser
import Foundation
import TocaiaCore

extension TTSProviderID: ExpressibleByArgument {}

enum TTSConfigResolver {
    struct Resolved {
        let provider: TTSProviderID
        let baseURL: URL?
        let model: String
    }

    static func resolve(
        providerFlag: TTSProviderID?,
        baseURLFlag: String?,
        modelFlag: String?,
        store: ConfigFileStore = .shared
    ) throws -> Resolved {
        let saved = store.current.tts

        let provider: TTSProviderID
        if let providerFlag {
            provider = providerFlag
        } else {
            provider = saved.providerID
        }

        let baseURL = try resolveBaseURL(
            flag: baseURLFlag,
            provider: provider,
            savedProvider: saved.providerID,
            savedBaseURL: saved.baseURL
        )
        let model = resolveModel(
            flag: modelFlag,
            provider: provider,
            savedProvider: saved.providerID,
            savedModel: saved.model
        )

        return Resolved(provider: provider, baseURL: baseURL, model: model)
    }

    private static func resolveBaseURL(
        flag: String?,
        provider: TTSProviderID,
        savedProvider: TTSProviderID,
        savedBaseURL: URL?
    ) throws -> URL? {
        if let flag {
            guard let u = URL(string: flag) else {
                throw ValidationError("invalid --base-url")
            }
            return u
        }
        if let envValue = ProcessInfo.processInfo.environment[EnvKey.ttsBaseURL], !envValue.isEmpty {
            guard let u = URL(string: envValue) else {
                throw ValidationError("invalid \(EnvKey.ttsBaseURL)")
            }
            return u
        }
        if provider == savedProvider, let saved = savedBaseURL, !saved.absoluteString.isEmpty {
            return saved
        }
        return provider.defaultBaseURL
    }

    private static func resolveModel(
        flag: String?,
        provider: TTSProviderID,
        savedProvider: TTSProviderID,
        savedModel: String
    ) -> String {
        if let flag, !flag.isEmpty {
            return flag
        }
        if let envValue = ProcessInfo.processInfo.environment[EnvKey.ttsModel], !envValue.isEmpty {
            return envValue
        }
        if provider == savedProvider, !savedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return savedModel
        }
        return provider.defaultModel
    }
}
