import CryptoKit
import Foundation

public struct AudioFixtureCache: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    private var fileManager: FileManager { .default }

    public static func defaultDirectory() -> URL {
        let base = URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".cache/tocaia/fixtures", isDirectory: true)
        return base
    }

    public struct Entry: Sendable {
        public let audioURL: URL
        public let metadataURL: URL
        public let key: String
    }

    public func entry(for scenario: Scenario, providerID: String, providerModel: String) throws -> Entry {
        guard FixtureGenerator.isValidID(scenario.id) else { throw ScenarioError.invalidID }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let key = Self.cacheKey(scenario: scenario, providerID: providerID, providerModel: providerModel)
        return Entry(
            audioURL: directory.appendingPathComponent("\(key).wav"),
            metadataURL: directory.appendingPathComponent("\(key).json"),
            key: key
        )
    }

    public func exists(_ entry: Entry) -> Bool {
        fileManager.fileExists(atPath: entry.audioURL.path)
            && fileManager.fileExists(atPath: entry.metadataURL.path)
    }

    public func write(generated: GeneratedFixture, into entry: Entry) throws {
        try Self.copy(from: generated.audioURL, to: entry.audioURL)
        try Self.copy(from: generated.metadataURL, to: entry.metadataURL)
    }

    static func copy(from: URL, to: URL) throws {
        guard from.resolvingSymlinksInPath() != to.resolvingSymlinksInPath() else { return }
        try Data(contentsOf: from, options: .mappedIfSafe).write(to: to, options: .atomic)
    }

    static func cacheKey(scenario: Scenario, providerID: String, providerModel: String) -> String {
        var hasher = SHA256()
        if (scenario.script.turns.last?.pauseAfterSeconds ?? 0) > 0 {
            hasher.update(data: Data("trailing-silence".utf8))
        }
        if let scriptData = try? MeetingScriptIO.encode(scenario.script) {
            hasher.update(data: scriptData)
        }
        hasher.update(data: Data(scenario.id.utf8))
        hasher.update(data: Data(scenario.language.utf8))
        hasher.update(data: Data(providerID.utf8))
        hasher.update(data: Data(providerModel.utf8))
        let digest = hasher.finalize()
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(scenario.id)-\(hex.prefix(16))"
    }
}
