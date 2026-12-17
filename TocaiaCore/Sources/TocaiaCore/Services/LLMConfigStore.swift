import Foundation

public final class LLMConfigStore: Sendable {
    private let store: ConfigFileStore
    private let broadcast = Broadcast<LLMConfig>()
    private let observerTask: Task<Void, Never>

    public init(store: ConfigFileStore = .shared) {
        self.store = store
        let broadcast = self.broadcast
        self.observerTask = Task.detached(priority: .utility) { [stream = store.stream()] in
            for await config in stream {
                broadcast.send(LLMConfig(
                    providerID: config.llm.providerID,
                    baseURL: config.llm.baseURL,
                    model: config.llm.model
                ))
            }
        }
    }

    deinit {
        observerTask.cancel()
    }

    public var current: LLMConfig {
        let slice = store.current.llm
        return LLMConfig(
            providerID: slice.providerID,
            baseURL: slice.baseURL,
            model: slice.model
        )
    }

    public func stream() -> AsyncStream<LLMConfig> {
        broadcast.subscribe()
    }

    public enum UpdateError: Error, Equatable {
        case invalidBaseURL
        case keyRequired
    }

    public func update(_ config: LLMConfig, apiKey: String? = nil) throws {
        let normalized = Self.normalize(config)
        guard let origin = LLMCredentials.origin(normalized.baseURL) else {
            throw UpdateError.invalidBaseURL
        }
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        try store.update { current in
            if let key, !key.isEmpty {
                current.credentials.llmAPIKey = key
                current.credentials.llmAPIKeyOrigin = origin
            } else if current.credentials.llmAPIKey != nil, current.llmKey(for: normalized.baseURL) == nil {
                throw UpdateError.keyRequired
            }
            current.llm = .init(
                providerID: normalized.providerID,
                baseURL: normalized.baseURL,
                model: normalized.model
            )
        }
    }

    public func reset() throws {
        try store.update { current in
            current.llm = .init()
            current.credentials.llmAPIKey = nil
        }
    }

    private static func normalize(_ config: LLMConfig) -> LLMConfig {
        var out = config
        if out.providerID.requiresExplicitBaseURL == false,
           let stock = out.providerID.defaultBaseURL,
           out.baseURL.absoluteString.isEmpty {
            out.baseURL = stock
        }
        if out.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.model = out.providerID.defaultModel
        }
        return out
    }
}
