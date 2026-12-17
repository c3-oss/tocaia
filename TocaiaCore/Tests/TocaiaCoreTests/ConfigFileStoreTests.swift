import Foundation
import Testing
@testable import TocaiaCore

@Suite("ConfigFileStore")
struct ConfigFileStoreTests {
    private static func makeTempURL() -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("tocaia-config-tests-\(UUID().uuidString)", isDirectory: true)
        return base.appendingPathComponent("config.json")
    }

    private static func cleanup(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    @Test("missing file yields the default config")
    func missingFileYieldsDefault() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }

        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        #expect(store.current == .default)
    }

    @Test("update persists across instances")
    func updateRoundTrips() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }

        let writer = ConfigFileStore(fileURL: url, migrator: { nil })
        try writer.update { config in
            config.credentials.openAIAPIKey = "sk-openai"
            config.credentials.llmAPIKey = "sk-llm"
            config.llm.providerID = .xai
            config.llm.model = "grok-build-0.1"
            config.ui.suggestionCardCorner = "top_leading"
        }

        let reader = ConfigFileStore(fileURL: url, migrator: { nil })
        #expect(reader.current.credentials.openAIAPIKey == "sk-openai")
        #expect(reader.current.credentials.llmAPIKey == "sk-llm")
        #expect(reader.current.llm.providerID == .xai)
        #expect(reader.current.llm.model == "grok-build-0.1")
        #expect(reader.current.ui.suggestionCardCorner == "top_leading")
    }

    @Test("A stale writer preserves another process's credential removal")
    func changesAreMergedAcrossStores() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let app = ConfigFileStore(fileURL: url, migrator: nil)
        let cli = ConfigFileStore(fileURL: url, migrator: nil)
        try LLMCredentials(store: app).setKey("marker")
        #expect(LLMCredentials(store: cli).currentKey() == "marker")
        try LLMCredentials(store: cli).setKey(nil)
        try app.update { $0.ui.language = "pt-BR" }
        #expect(cli.current.ui.language == "pt-BR")
        #expect(app.current.credentials.llmAPIKey == nil)
        #expect(ConfigFileStore(fileURL: url, migrator: nil).current.credentials.llmAPIKey == nil)
    }

    @Test("Recreating a removed file starts with empty credentials")
    func removedFile() async throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let store = ConfigFileStore(fileURL: url, migrator: nil)
        try OpenAICredentials(store: store).setKey("marker")
        var changes = store.stream().makeAsyncIterator()
        try FileManager.default.removeItem(at: url)
        #expect(store.current == .default)
        try store.update { $0.ui.language = "en" }
        let removal = await changes.next()
        #expect(removal == ConfigFileStore.Config.default)
        let reopened = ConfigFileStore(fileURL: url, migrator: nil)
        #expect(reopened.current.credentials.openAIAPIKey == nil)
        #expect(reopened.current.ui.language == "en")
    }

    @Test("Concurrent writers read and replace under a shared file lock")
    func concurrentIncrements() async throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let stores = (0..<4).map { _ in ConfigFileStore(fileURL: url, migrator: nil) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for store in stores {
                group.addTask {
                    for _ in 0..<10 {
                        try store.update { $0.version += 1 }
                    }
                }
            }
            try await group.waitForAll()
        }
        for store in stores { #expect(store.current.version == 41) }
    }

    @Test("Changing chat origin requires an atomic replacement key")
    func changeOrigin() throws {
        let store = ConfigFileStore.inMemory()
        let keys = LLMCredentials(store: store)
        let llm = LLMConfigStore(store: store)
        let original = llm.current
        let other = LLMConfig(providerID: .custom, baseURL: URL(string: "https://chat.example/v2")!, model: "model")
        try llm.update(original, apiKey: "first")
        #expect(throws: LLMConfigStore.UpdateError.keyRequired) {
            try llm.update(other, apiKey: "  ")
        }
        #expect(llm.current == original)
        #expect(keys.currentKey(for: other.baseURL) == nil)
        #expect(keys.currentKey(for: original.baseURL) == "first")
        try llm.update(other, apiKey: " second ")
        #expect(keys.currentKey(for: original.baseURL) == nil)
        #expect(keys.currentKey(for: other.baseURL) == "second")
        try llm.update(.init(providerID: .custom, baseURL: URL(string: "https://CHAT.example:443/v3")!, model: "new"))
        #expect(keys.currentKey() == "second")
        try llm.reset()
        #expect(llm.current == .default)
        #expect(keys.currentKey() == nil)
        #expect(store.current.credentials.llmAPIKeyOrigin == nil)
    }

    @Test("Legacy chat keys are bound before a hand edit changes the destination")
    func bindsExistingKeyToOrigin() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let legacy = ConfigFileStore.Config(credentials: .init(llmAPIKey: "first"))
        try JSONEncoder().encode(legacy).write(to: url)
        let store = ConfigFileStore(fileURL: url, migrator: nil)
        let keys = LLMCredentials(store: store)
        #expect(keys.currentKey() == "first")
        var edited = try JSONDecoder().decode(ConfigFileStore.Config.self, from: Data(contentsOf: url))
        #expect(edited.credentials.llmAPIKeyOrigin == URL(string: "https://api.openai.com"))
        edited.llm.baseURL = URL(string: "https://other.example/v1")!
        try JSONEncoder().encode(edited).write(to: url, options: .atomic)
        #expect(keys.currentKey() == nil)
        #expect(ConfigFileStore(fileURL: url, migrator: nil).current.llmKey(for: edited.llm.baseURL) == nil)
    }

    @Test("Origin matching verifies scheme, port, host and user information")
    func matchesOrigin() {
        let base = URL(string: "https://chat.example/v1")!
        for value in ["http://chat.example/v1", "https://chat.example:8443", "https://sub.chat.example",
                      "https://user@chat.example", "file:///tmp/chat", "/relative"] {
            #expect(!LLMCredentials.sameOrigin(base, URL(string: value)!))
        }
        #expect(LLMCredentials.sameOrigin(base, URL(string: "https://CHAT.example:443/path")!))
    }

    @Test("An incomplete edit preserves the last snapshot and only publishes the repaired file")
    func invalidExternalUpdate() async throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }
        let store = ConfigFileStore(fileURL: url, migrator: nil)
        try LLMCredentials(store: store).setKey("first")
        let original = store.current
        var changes = store.stream().makeAsyncIterator()
        let invalid = Data("unfinished".utf8)
        try invalid.write(to: url, options: .atomic)
        #expect(store.current == original)
        #expect(throws: DecodingError.self) {
            try LLMConfigStore(store: store).update(.default, apiKey: "second")
        }
        #expect(try Data(contentsOf: url) == invalid)
        #expect(LLMCredentials(store: store).currentKey() == "first")

        var repaired = original
        repaired.ui.language = "pt-BR"
        try JSONEncoder().encode(repaired).write(to: url, options: .atomic)
        #expect(store.current == repaired)
        try store.update { $0.ui.language = "en" }
        let firstChange = await changes.next()
        #expect(firstChange == repaired)
    }

    @Test("malformed file is quarantined and replaced with defaults")
    func malformedFileIsQuarantined() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }

        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "not json".data(using: .utf8)!.write(to: url)

        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        #expect(store.current == .default)

        // Original bytes preserved in a .broken-<stamp> sibling, not destroyed.
        let dir = url.deletingLastPathComponent()
        let siblings = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let broken = siblings.first { $0.hasPrefix("\(url.lastPathComponent).broken-") }
        #expect(broken != nil)
        let brokenContent = try String(contentsOf: dir.appendingPathComponent(broken ?? ""), encoding: .utf8)
        #expect(brokenContent == "not json")

        // The live path now holds a valid, decodable default config.
        let reread = ConfigFileStore(fileURL: url, migrator: { nil })
        #expect(reread.current == .default)
    }

    @Test("quarantined credentials survive subsequent updates")
    func quarantinedFileRemainsRecoverableAfterUpdates() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }

        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        // A config the user hand-edited into invalidity (dangling brace/quote).
        let original = "{ \"credentials\": { \"openai_api_key\": \"sk-precious\" "
        try original.data(using: .utf8)!.write(to: url)

        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        for i in 0..<5 {
            try store.update { $0.ui.suggestionCardCorner = "corner-\(i)" }
        }

        let dir = url.deletingLastPathComponent()
        let siblings = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let broken = siblings.first { $0.hasPrefix("\(url.lastPathComponent).broken-") }
        #expect(broken != nil)
        let brokenContent = try String(contentsOf: dir.appendingPathComponent(broken ?? ""), encoding: .utf8)
        #expect(brokenContent == original)
        #expect(brokenContent.contains("sk-precious"))
    }

    @Test("writing over a loosened config re-asserts 0600")
    func writeReassertsPermsOverLooseFile() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }

        let seeder = ConfigFileStore(fileURL: url, migrator: { nil })
        try seeder.update { $0.credentials.openAIAPIKey = "sk-seed" }
        // Simulate a file that drifted to world-readable perms.
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)

        try seeder.update { $0.credentials.llmAPIKey = "sk-second" }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(perms == 0o600)
    }

    @Test("file is written with 0600 perms and directory with 0700")
    func writesAreLockedDown() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }

        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        try store.update { $0.credentials.openAIAPIKey = "sk-x" }

        let fileAttrs = try FileManager.default.attributesOfItem(atPath: url.path)
        let filePerms = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(filePerms == 0o600)

        let dirAttrs = try FileManager.default.attributesOfItem(atPath: url.deletingLastPathComponent().path)
        let dirPerms = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect(dirPerms == 0o700)
    }

    @Test("migrator runs only when no file exists")
    func migratorRunsOnceThenStops() throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }

        let migratedConfig = ConfigFileStore.Config(
            llm: .init(providerID: .openrouter, baseURL: URL(string: "https://openrouter.ai/api/v1")!, model: "openai/gpt-4o-mini"),
            ui: .init(suggestionCardCorner: "top_trailing")
        )

        let calls = Counter()
        let migrator: @Sendable () -> ConfigFileStore.Config? = {
            calls.bump()
            return migratedConfig
        }

        let first = ConfigFileStore(fileURL: url, migrator: migrator)
        #expect(first.current.llm.providerID == .openrouter)
        #expect(first.current.ui.suggestionCardCorner == "top_trailing")
        #expect(calls.value == 1)

        let second = ConfigFileStore(fileURL: url, migrator: migrator)
        #expect(second.current.llm.providerID == .openrouter)
        #expect(calls.value == 1)
    }

    @Test("update emits the new config through the stream")
    func streamEmitsOnUpdate() async throws {
        let url = Self.makeTempURL()
        defer { Self.cleanup(url) }

        let store = ConfigFileStore(fileURL: url, migrator: { nil })
        let stream = store.stream()

        let task = Task { () -> ConfigFileStore.Config? in
            var it = stream.makeAsyncIterator()
            return await it.next()
        }

        try store.update { $0.credentials.openAIAPIKey = "sk-emitted" }

        let received = await task.value
        #expect(received?.credentials.openAIAPIKey == "sk-emitted")
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0
    var value: Int { lock.withLock { _value } }
    func bump() { lock.withLock { _value += 1 } }
}
