import Foundation
import Testing
@testable import TocaiaCore

@Suite("SwiftDataMeetingStore screenshot cleanup")
struct SwiftDataMeetingStoreScreenshotTests {

    private static func tempRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("tocaia-shots-\(UUID().uuidString)", isDirectory: true)
    }

    @Test("deleting a meeting removes its screenshot directory and files")
    func deleteRemovesScreenshots() async throws {
        let store = try makeInMemoryMeetingStore()
        let root = Self.tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let meeting = try await store.startMeeting(title: "vision", inputContext: nil)
        let dir = root.appendingPathComponent(meeting.id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let imageURL = dir.appendingPathComponent("\(UUID().uuidString).png")
        try Data([0x1, 0x2, 0x3]).write(to: imageURL)
        // An orphaned PNG with no DB row still lives under the same dir.
        let orphan = dir.appendingPathComponent("orphan.png")
        try Data([0x9]).write(to: orphan)

        try await store.appendScreenshot(
            MeetingScreenshot(
                id: UUID(),
                capturedAt: .now,
                triggerPhrase: "see this",
                ocrText: "",
                imagePath: imageURL.path
            ),
            to: meeting.id
        )

        #expect(FileManager.default.fileExists(atPath: imageURL.path))
        try await store.deleteMeeting(id: meeting.id)

        #expect(!FileManager.default.fileExists(atPath: imageURL.path))
        #expect(!FileManager.default.fileExists(atPath: orphan.path))
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }

    @Test("deleting a meeting succeeds when screenshot files are already gone")
    func deleteSucceedsWhenFilesMissing() async throws {
        let store = try makeInMemoryMeetingStore()
        let root = Self.tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let meeting = try await store.startMeeting(title: "vision", inputContext: nil)
        let missingPath = root
            .appendingPathComponent(meeting.id.uuidString, isDirectory: true)
            .appendingPathComponent("gone.png").path
        try await store.appendScreenshot(
            MeetingScreenshot(
                id: UUID(),
                capturedAt: .now,
                triggerPhrase: nil,
                ocrText: "",
                imagePath: missingPath
            ),
            to: meeting.id
        )

        try await store.deleteMeeting(id: meeting.id)
        let remaining = await store.listMeetings()
        #expect(!remaining.contains { $0.id == meeting.id })
    }
}
