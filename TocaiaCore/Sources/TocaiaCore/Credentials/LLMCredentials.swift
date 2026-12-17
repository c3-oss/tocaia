import Foundation

public final class LLMCredentials: Sendable {
    private enum Source: Sendable {
        case file(ConfigFileStore)
        case literal(String)
    }

    private let source: Source

    public init(store: ConfigFileStore = .shared) {
        source = .file(store)
    }

    private init(rawKey: String) {
        source = .literal(rawKey)
    }

    public static func inMemory(rawKey: String) -> LLMCredentials {
        LLMCredentials(rawKey: rawKey)
    }

    public static func isValidBaseURL(_ url: URL) -> Bool {
        origin(url) != nil
    }

    public static func sameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let origin = origin(lhs) else { return false }
        return origin == self.origin(rhs)
    }

    static func origin(_ url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else { return nil }
        var result = URLComponents()
        result.scheme = scheme
        result.host = host
        if let port = url.port {
            guard (1...65535).contains(port) else { return nil }
            if port != (scheme == "https" ? 443 : 80) { result.port = port }
        }
        return result.url
    }

    public func currentKey(for baseURL: URL? = nil) -> String? {
        switch source {
        case .file(let store):
            let config = store.current
            return config.llmKey(for: baseURL ?? config.llm.baseURL)
        case .literal(let key):
            return key
        }
    }

    public var isConfigured: Bool {
        guard let key = currentKey() else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func setKey(_ key: String?) throws {
        guard case .file(let store) = source else { return }
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        try store.update { config in
            config.credentials.llmAPIKey = (trimmed?.isEmpty ?? true) ? nil : trimmed
            config.credentials.llmAPIKeyOrigin = Self.origin(config.llm.baseURL)
        }
    }
}
