import Foundation
import SQLite3
import SwiftData
import os

public enum PersistenceContainer {
    private static let log = Logger(subsystem: "app.tocaia.Tocaia", category: "persistence")
    private static let storage = make(at: try? storeURL())

    public static var shared: ModelContainer { storage.container }
    public static var isVolatile: Bool { storage.isVolatile }

    static var schema: Schema {
        Schema([
            MeetingRecord.self,
            TranscriptSegmentRecord.self,
            DecisionRecord.self,
            ActionItemRecord.self,
            LinkMentionRecord.self,
            ScreenshotRecord.self,
            SuggestionFeedbackRecord.self,
        ])
    }

    static func make(
        at url: URL?,
        open: (Schema, ModelConfiguration) throws -> ModelContainer = {
            try ModelContainer(for: $0, configurations: [$1])
        }
    ) -> (container: ModelContainer, isVolatile: Bool) {
        let schema = Self.schema
        if let url {
            let config = ModelConfiguration("Tocaia", schema: schema, url: url, cloudKitDatabase: .none)
            do {
                return (try open(schema, config), false)
            } catch {
                log.error("Cannot open meeting store: \(error.localizedDescription, privacy: .private)")
            }
            if hasCorruption(at: url) {
                do {
                    try quarantineStore(at: url)
                    return (try open(schema, config), false)
                } catch {
                    log.error("Cannot recover meeting store: \(error.localizedDescription, privacy: .private)")
                }
            }
        }

        log.error("Using temporary meeting storage")
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        do {
            return (try ModelContainer(for: schema, configurations: [memory]), true)
        } catch {
            fatalError("PersistenceContainer: unable to construct any ModelContainer")
        }
    }

    // SwiftData can wrap transient failures and corruption in the same load error.
    static func hasCorruption(at url: URL) -> Bool {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            return false
        }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let prepared = sqlite3_prepare_v2(database, "PRAGMA quick_check(1)", -1, &statement, nil)
        let status = prepared == SQLITE_OK ? sqlite3_step(statement) : prepared
        if status == SQLITE_CORRUPT || status == SQLITE_NOTADB { return true }
        guard status == SQLITE_ROW, let result = sqlite3_column_text(statement, 0) else { return false }
        return String(cString: result) != "ok"
    }

    static func quarantineStore(at url: URL) throws {
        let fm = FileManager.default
        let backup = url.path + ".broken-" + UUID().uuidString
        var moved: [(URL, URL)] = []
        do {
            for suffix in ["", "-wal", "-shm", "-journal"] {
                let original = URL(fileURLWithPath: url.path + suffix)
                guard suffix.isEmpty || fm.fileExists(atPath: original.path) else { continue }
                let destination = URL(fileURLWithPath: backup + suffix)
                try fm.moveItem(at: original, to: destination)
                moved.append((original, destination))
            }
        } catch {
            for (original, destination) in moved.reversed() {
                do {
                    try fm.moveItem(at: destination, to: original)
                } catch {
                    log.error("Cannot restore a quarantined meeting store file")
                }
            }
            throw error
        }
    }

    private static func storeURL() throws -> URL {
        let fm = FileManager.default
        let base = try fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = base.appendingPathComponent("Tocaia", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("store.sqlite")
    }
}
