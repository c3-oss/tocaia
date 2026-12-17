import Foundation

public final class OpenAICredentials: Sendable {
    private let store: ConfigFileStore

    public init(store: ConfigFileStore = .shared) {
        self.store = store
    }

    public static func inMemory(rawKey: String) -> OpenAICredentials {
        OpenAICredentials(store: .inMemory(.init(credentials: .init(openAIAPIKey: rawKey))))
    }

    public func currentKey() -> String? {
        store.current.credentials.openAIAPIKey
    }

    public var isConfigured: Bool {
        guard let key = currentKey() else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func setKey(_ key: String?) throws {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        try store.update { config in
            config.credentials.openAIAPIKey = (trimmed?.isEmpty ?? true) ? nil : trimmed
        }
    }
}
