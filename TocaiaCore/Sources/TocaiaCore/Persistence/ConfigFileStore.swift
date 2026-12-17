import Darwin
import Foundation
import os

public final class ConfigFileStore: @unchecked Sendable {
    public static let shared = ConfigFileStore()

    public static func defaultURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".tocaia/config.json")
    }

    public struct Config: Sendable, Codable, Equatable {
        public var version: Int
        public var credentials: Credentials
        public var llm: LLM
        public var tts: TTS
        public var ui: UI
        public var mcp: MCP

        public init(
            version: Int = 1,
            credentials: Credentials = .init(),
            llm: LLM = .init(),
            tts: TTS = .init(),
            ui: UI = .init(),
            mcp: MCP = .init()
        ) {
            self.version = version
            self.credentials = credentials
            self.llm = llm
            self.tts = tts
            self.ui = ui
            self.mcp = mcp
        }

        public static let `default` = Config()

        /// Older files lack `mcp`/`tts` sections; fill with defaults when absent.
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
            self.credentials = try container.decodeIfPresent(Credentials.self, forKey: .credentials) ?? .init()
            self.llm = try container.decodeIfPresent(LLM.self, forKey: .llm) ?? .init()
            self.tts = try container.decodeIfPresent(TTS.self, forKey: .tts) ?? .init()
            self.ui = try container.decodeIfPresent(UI.self, forKey: .ui) ?? .init()
            self.mcp = try container.decodeIfPresent(MCP.self, forKey: .mcp) ?? .init()
        }

        public func llmKey(for baseURL: URL) -> String? {
            guard let origin = LLMCredentials.origin(llm.baseURL),
                  origin == LLMCredentials.origin(baseURL),
                  credentials.llmAPIKeyOrigin == nil || credentials.llmAPIKeyOrigin == origin else {
                return nil
            }
            return credentials.llmAPIKey
        }

        fileprivate mutating func bindLLMKey() {
            credentials.llmAPIKeyOrigin = credentials.llmAPIKey == nil ? nil : LLMCredentials.origin(llm.baseURL)
        }

        public struct Credentials: Sendable, Codable, Equatable {
            public var openAIAPIKey: String?
            public var llmAPIKey: String?
            public internal(set) var llmAPIKeyOrigin: URL?

            public init(openAIAPIKey: String? = nil, llmAPIKey: String? = nil) {
                self.openAIAPIKey = openAIAPIKey
                self.llmAPIKey = llmAPIKey
            }

            enum CodingKeys: String, CodingKey {
                case openAIAPIKey = "openai_api_key"
                case llmAPIKey    = "llm_api_key"
                case llmAPIKeyOrigin = "llm_api_key_origin"
            }
        }

        public struct LLM: Sendable, Codable, Equatable {
            public var providerID: LLMProviderID
            public var baseURL: URL
            public var model: String

            public init(
                providerID: LLMProviderID = LLMConfig.default.providerID,
                baseURL: URL = LLMConfig.default.baseURL,
                model: String = LLMConfig.default.model
            ) {
                self.providerID = providerID
                self.baseURL = baseURL
                self.model = model
            }

            enum CodingKeys: String, CodingKey {
                case providerID = "provider_id"
                case baseURL    = "base_url"
                case model
            }
        }

        public struct TTS: Sendable, Codable, Equatable {
            public var providerID: TTSProviderID
            public var baseURL: URL?
            public var model: String

            public init(
                providerID: TTSProviderID = TTSConfig.default.providerID,
                baseURL: URL? = TTSConfig.default.baseURL,
                model: String = TTSConfig.default.model
            ) {
                self.providerID = providerID
                self.baseURL = baseURL
                self.model = model
            }

            enum CodingKeys: String, CodingKey {
                case providerID = "provider_id"
                case baseURL    = "base_url"
                case model
            }
        }

        public struct UI: Sendable, Codable, Equatable {
            public var suggestionCardCorner: String
            public var language: String?
            public var suggestionAutoDismissSeconds: Double
            public var suggestionMaxVisible: Int

            public static let defaultAutoDismissSeconds: Double = 15
            public static let defaultMaxVisible: Int = 4
            public static let minAutoDismissSeconds: Double = 3
            public static let maxAutoDismissSeconds: Double = 120
            public static let maxMaxVisible: Int = 4

            public init(
                suggestionCardCorner: String = "bottom_trailing",
                language: String? = nil,
                suggestionAutoDismissSeconds: Double = UI.defaultAutoDismissSeconds,
                suggestionMaxVisible: Int = UI.defaultMaxVisible
            ) {
                self.suggestionCardCorner = suggestionCardCorner
                self.language = language
                self.suggestionAutoDismissSeconds = suggestionAutoDismissSeconds
                self.suggestionMaxVisible = suggestionMaxVisible
            }

            public init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                self.suggestionCardCorner = try container.decodeIfPresent(String.self, forKey: .suggestionCardCorner)
                    ?? "bottom_trailing"
                self.language = try container.decodeIfPresent(String.self, forKey: .language)
                let rawDuration = try container.decodeIfPresent(Double.self, forKey: .suggestionAutoDismissSeconds)
                    ?? UI.defaultAutoDismissSeconds
                self.suggestionAutoDismissSeconds = UI.clampDuration(rawDuration)
                let rawMax = try container.decodeIfPresent(Int.self, forKey: .suggestionMaxVisible)
                    ?? UI.defaultMaxVisible
                self.suggestionMaxVisible = UI.clampMaxVisible(rawMax)
            }

            public static func clampDuration(_ value: Double) -> Double {
                min(max(value, minAutoDismissSeconds), maxAutoDismissSeconds)
            }

            public static func clampMaxVisible(_ value: Int) -> Int {
                min(max(value, 1), maxMaxVisible)
            }

            enum CodingKeys: String, CodingKey {
                case suggestionCardCorner = "suggestion_card_corner"
                case language
                case suggestionAutoDismissSeconds = "suggestion_auto_dismiss_seconds"
                case suggestionMaxVisible = "suggestion_max_visible"
            }
        }

        public struct MCP: Sendable, Codable, Equatable {
            public var customServers: [MCPServerConfig]

            public init(customServers: [MCPServerConfig] = []) {
                self.customServers = customServers
            }

            enum CodingKeys: String, CodingKey {
                case customServers = "custom_servers"
            }
        }
    }

    private struct FileVersion: Equatable {
        let inode: ino_t
        let seconds: time_t
        let nanoseconds: Int

        init?(_ url: URL) {
            var info = stat()
            guard stat(url.path, &info) == 0 else { return nil }
            inode = info.st_ino
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    private let fileURL: URL?
    private let lock = OSAllocatedUnfairLock()
    private var cached: Config
    private var version: FileVersion?
    private var watcher: DispatchSourceFileSystemObject?
    private let broadcast = Broadcast<Config>()
    private static let log = Logger(subsystem: "app.tocaia.Tocaia", category: "config.file")

    private init(inMemory config: Config) {
        fileURL = nil
        cached = config
        if cached.credentials.llmAPIKeyOrigin == nil { cached.bindLLMKey() }
    }

    public static func inMemory(_ config: Config = .default) -> ConfigFileStore {
        ConfigFileStore(inMemory: config)
    }

    public init(
        fileURL: URL = ConfigFileStore.defaultURL(),
        migrator: (@Sendable () -> Config?)? = ConfigFileStore.defaultMigrator
    ) {
        self.fileURL = fileURL
        cached = .default
        do {
            try Self.withExclusiveAccess(to: fileURL) {
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    do {
                        cached = try Self.read(from: fileURL)
                        if cached.credentials.llmAPIKey != nil, cached.credentials.llmAPIKeyOrigin == nil {
                            cached.bindLLMKey()
                            try Self.write(cached, to: fileURL)
                        }
                        version = FileVersion(fileURL)
                        return
                    } catch is DecodingError {
                        try Self.quarantine(fileURL)
                    }
                }
                cached = migrator?() ?? .default
                cached.bindLLMKey()
                try Self.write(cached, to: fileURL)
                version = FileVersion(fileURL)
            }
        } catch {
            Self.log.error("Could not initialize configuration")
        }
        observeWrites(in: fileURL.deletingLastPathComponent())
    }

    deinit {
        watcher?.cancel()
    }

    public var current: Config {
        lock.withLock {
            guard let fileURL else { return cached }
            let observed = FileVersion(fileURL)
            if let observed, observed == version { return cached }
            guard let latest = try? Self.readOrDefaultIfMissing(from: fileURL) else {
                version = nil
                return cached
            }
            version = observed
            if cached != latest {
                cached = latest
                broadcast.send(latest)
            }
            return latest
        }
    }

    public func stream() -> AsyncStream<Config> {
        broadcast.subscribe()
    }

    public func update(_ block: (inout Config) throws -> Void) throws {
        try lock.withLockUnchecked {
            if let fileURL {
                try Self.withExclusiveAccess(to: fileURL) {
                    var latest = try Self.readOrDefaultIfMissing(from: fileURL)
                    try Self.apply(block, to: &latest)
                    try Self.write(latest, to: fileURL)
                    cached = latest
                    version = FileVersion(fileURL)
                }
            } else {
                try Self.apply(block, to: &cached)
            }
            broadcast.send(cached)
        }
    }

    private static func apply(_ block: (inout Config) throws -> Void, to config: inout Config) throws {
        var next = config
        try block(&next)
        if next.credentials.llmAPIKey != config.credentials.llmAPIKey || next.credentials.llmAPIKey == nil {
            next.bindLLMKey()
        }
        config = next
    }

    private func observeWrites(in directory: URL) {
        let fd = open(directory.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: .write, queue: .global(qos: .utility)
        )
        source.setEventHandler { [weak self] in _ = self?.current }
        source.setCancelHandler { close(fd) }
        watcher = source
        source.resume()
    }

    private static func withExclusiveAccess(to url: URL, _ operation: () throws -> Void) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        // The lock must survive replacement of the config inode.
        let lockURL = directory.appendingPathComponent(".\(url.lastPathComponent).lock")
        let fd = open(lockURL.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            if errno != EINTR { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        try operation()
    }

    private static func read(from url: URL) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
    }

    private static func readOrDefaultIfMissing(from url: URL) throws -> Config {
        do {
            return try read(from: url)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .default
        }
    }

    private static func quarantine(_ url: URL) throws {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "")
        let destination = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).broken-\(stamp)")
        try FileManager.default.moveItem(at: url, to: destination)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        log.error("Quarantined malformed configuration")
    }

    private static func write(_ config: Config, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        let tmpURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        let fd = open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            guard rename(tmpURL.path, url.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            throw error
        }
    }

    public static let defaultMigrator: @Sendable () -> Config? = {
        let defaults = UserDefaults.standard
        var migrated = Config.default
        var any = false

        if let data = defaults.data(forKey: "app.tocaia.llm.config.v1") {
            if let oldLLM = try? JSONDecoder().decode(LLMConfig.self, from: data) {
                migrated.llm = Config.LLM(
                    providerID: oldLLM.providerID,
                    baseURL: oldLLM.baseURL,
                    model: oldLLM.model
                )
                any = true
            }
        }
        if let corner = defaults.string(forKey: "tocaia.card.corner"), !corner.isEmpty {
            migrated.ui.suggestionCardCorner = corner
            any = true
        }
        return any ? migrated : nil
    }
}
