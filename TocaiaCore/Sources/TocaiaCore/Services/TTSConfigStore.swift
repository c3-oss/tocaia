import Foundation
import os

public final class TTSConfigStore: @unchecked Sendable {
    private let store: ConfigFileStore
    private let broadcast = Broadcast<TTSConfig>()
    private let observerTask: Task<Void, Never>
    private static let log = Logger(subsystem: "app.tocaia.Tocaia", category: "tts.config")

    public init(store: ConfigFileStore = .shared) {
        self.store = store
        let broadcast = self.broadcast
        self.observerTask = Task.detached(priority: .utility) { [stream = store.stream()] in
            for await config in stream {
                broadcast.send(TTSConfig(
                    providerID: config.tts.providerID,
                    baseURL: config.tts.baseURL,
                    model: config.tts.model
                ))
            }
        }
    }

    deinit {
        observerTask.cancel()
    }

    public var current: TTSConfig {
        let slice = store.current.tts
        return TTSConfig(
            providerID: slice.providerID,
            baseURL: slice.baseURL,
            model: slice.model
        )
    }

    public func stream() -> AsyncStream<TTSConfig> {
        broadcast.subscribe()
    }

    public func update(_ config: TTSConfig) {
        let normalized = TTSConfigStore.normalize(config)
        do {
            try store.update { c in
                c.tts = ConfigFileStore.Config.TTS(
                    providerID: normalized.providerID,
                    baseURL: normalized.baseURL,
                    model: normalized.model
                )
            }
        } catch {
            Self.log.error("Failed to persist TTSConfig: \(String(describing: error), privacy: .public)")
        }
    }

    public func reset() {
        update(.default)
    }

    private static func normalize(_ config: TTSConfig) -> TTSConfig {
        var out = config
        if out.baseURL == nil, let stock = out.providerID.defaultBaseURL {
            out.baseURL = stock
        }
        if out.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            out.model = out.providerID.defaultModel
        }
        return out
    }
}
