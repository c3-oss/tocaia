import Foundation
import Testing
@testable import TocaiaCore

@Suite("Screenshot capture cleanup")
struct ScreenshotCaptureServiceTests {
    @Test func discardOnlyRemovesOwnedFile() async throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? manager.removeItem(at: root) }
        let service: any ScreenshotCaptureService = LiveScreenshotCaptureService(rootDirectory: root)
        let meetingID = UUID()
        let id = UUID()
        let directory = root.appendingPathComponent(meetingID.uuidString, isDirectory: true)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let image = directory.appendingPathComponent("\(id.uuidString).png")
        let sibling = directory.appendingPathComponent("other.png")
        try Data([1]).write(to: image)
        try Data([2]).write(to: sibling)
        let screenshot = MeetingScreenshot(id: id, capturedAt: .now, triggerPhrase: nil, ocrText: "", imagePath: image.path)
        let mismatch = MeetingScreenshot(id: id, capturedAt: .now, triggerPhrase: nil, ocrText: "", imagePath: sibling.path)

        await service.discard(screenshot, for: UUID())
        await service.discard(mismatch, for: meetingID)
        #expect(manager.fileExists(atPath: image.path))
        #expect(manager.fileExists(atPath: sibling.path))

        await service.discard(screenshot, for: meetingID)
        #expect(!manager.fileExists(atPath: image.path))
        #expect(manager.fileExists(atPath: sibling.path))
    }
}
