import Darwin
import Foundation
import SwiftData
import Testing
@testable import TocaiaCore

@Suite("Persistent store recovery")
struct PersistenceContainerTests {
    private func temporaryURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("store.sqlite")
    }

    private func interruptCapture(in container: ModelContainer) async throws -> Meeting {
        let owner = SwiftDataMeetingStore(modelContainer: container)
        let meeting = try await owner.startMeeting(title: "Interrupted", inputContext: "Agenda")
        let segment = TranscriptSegment(
            timestamp: meeting.startedAt.addingTimeInterval(9),
            speaker: .me,
            text: "Saved speech"
        )
        try await owner.appendSegment(segment, to: meeting.id)

        let observer = SwiftDataMeetingStore(modelContainer: container)
        #expect(await observer.listMeetings().isEmpty)
        #expect(await observer.detail(for: meeting.id) == nil)
        await #expect(throws: MeetingStoreError.activeMeeting) {
            try await observer.deleteMeeting(id: meeting.id)
        }
        await #expect(throws: MeetingStoreError.activeMeeting) {
            try await observer.markCaptureEnded(meetingID: meeting.id, at: .now)
        }
        let shot = MeetingScreenshot(
            capturedAt: meeting.startedAt.addingTimeInterval(18),
            triggerPhrase: nil,
            ocrText: "Screen",
            imagePath: nil
        )
        try await owner.appendScreenshot(shot, to: meeting.id)
        #expect(await owner.detail(for: meeting.id)?.meeting.captureInterrupted == false)
        return meeting
    }

    @Test("A stopped process leaves recoverable speech and a stable end estimate")
    func interruptedCapture() async throws {
        let url = try temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let initial = PersistenceContainer.make(at: url)
        try #require(!initial.isVolatile)
        let meeting = try await interruptCapture(in: initial.container)
        let reopened = PersistenceContainer.make(at: url)
        try #require(!reopened.isVolatile)
        let store = SwiftDataMeetingStore(modelContainer: reopened.container)
        let recovered = await store.listMeetings().first
        #expect(recovered?.id == meeting.id)
        #expect(recovered?.captureInterrupted == true)
        #expect(recovered?.summaryPending == true)
        #expect(recovered?.summaryRecovery == .generate)
        #expect(recovered?.duration == 18)
        let detail = await store.detail(for: meeting.id)
        #expect(detail?.meeting == recovered)
        #expect(detail?.transcript.map(\.text) == ["Saved speech"])
        #expect(detail?.screenshots.map(\.ocrText) == ["Screen"])

        let context = ModelContext(reopened.container)
        let record = try #require(try context.fetch(FetchDescriptor<MeetingRecord>()).first)
        #expect(record.endedAt == nil)
        #expect(!record.captureInterrupted)
        try await store.savePartialSummary(meetingID: meeting.id, contextBrief: nil)
        let afterFailure = SwiftDataMeetingStore(modelContainer: reopened.container)
        #expect(await afterFailure.detail(for: meeting.id)?.meeting.summaryRecovery == .retry)
        try await store.savePartialSummary(meetingID: meeting.id, contextBrief: "Partial")
        try await store.finalize(meetingID: meeting.id, decisions: [], actionItems: [], contextBrief: "Complete")
        let afterRetry = SwiftDataMeetingStore(modelContainer: reopened.container)
        let completed = await afterRetry.detail(for: meeting.id)
        #expect(completed?.meeting.captureInterrupted == true)
        #expect(completed?.meeting.summaryPending == false)
        #expect(completed?.meeting.duration == 18)
        #expect(completed?.meeting.contextBrief == "Complete")
    }

    @Test("A PID owned by another user leaves an interrupted meeting accessible", .enabled(if: geteuid() != 0))
    func foreignCaptureOwner() async throws {
        let schema = PersistenceContainer.schema
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        let context = ModelContext(container)
        let meeting = MeetingRecord(id: UUID(), title: "Interrupted", startedAt: .now)
        meeting.captureOwnerPID = 1 // launchd runs as root.
        context.insert(meeting)
        let segment = TranscriptSegmentRecord(TranscriptSegment(
            timestamp: meeting.startedAt.addingTimeInterval(9), speaker: .me, text: "Saved speech"
        ))
        segment.meeting = meeting
        context.insert(segment)
        try context.save()

        let store = SwiftDataMeetingStore(modelContainer: container)
        #expect(await store.listMeetings().map(\.id) == [meeting.id])
        let detail = await store.detail(for: meeting.id)
        #expect(detail?.meeting.captureInterrupted == true)
        #expect(detail?.meeting.duration == 9)
        #expect(detail?.transcript.map(\.text) == ["Saved speech"])
        try await store.deleteMeeting(id: meeting.id)
        #expect(await store.listMeetings().isEmpty)
    }

    @Test("Orphaned captures without final speech stay distinct from another running process")
    func unfinishedWithoutSpeech() async throws {
        let schema = PersistenceContainer.schema
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        let context = ModelContext(container)
        let empty = MeetingRecord(id: UUID(), title: "Empty", startedAt: .now)
        let partial = MeetingRecord(id: UUID(), title: "Interim", startedAt: .now)
        let active = MeetingRecord(id: UUID(), title: "Another process", startedAt: .now)
        active.captureOwnerPID = getppid()
        let reused = MeetingRecord(id: UUID(), title: "Reused PID", startedAt: Date(timeIntervalSince1970: 1))
        reused.captureOwnerPID = active.captureOwnerPID
        context.insert(reused)
        context.insert(active)
        context.insert(empty)
        context.insert(partial)
        let segment = TranscriptSegmentRecord(TranscriptSegment(
            timestamp: partial.startedAt.addingTimeInterval(7),
            speaker: .me,
            text: "Interim",
            isFinal: false
        ))
        segment.meeting = partial
        context.insert(segment)
        try context.save()
        let store = SwiftDataMeetingStore(modelContainer: container)
        let history = await store.listMeetings()
        #expect(await store.detail(for: active.id) == nil)
        #expect(history.count == 3)
        #expect(history.contains { $0.id == reused.id })
        #expect(history.allSatisfy { $0.captureInterrupted && !$0.summaryPending })
        #expect(history.first { $0.id == empty.id }?.duration == 0)
        #expect(history.first { $0.id == partial.id }?.duration == 7)
    }

    @Test("An open failure on an intact database preserves history and reports temporary storage")
    func transientOpenFailure() async throws {
        let url = try temporaryURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let initial = PersistenceContainer.make(at: url)
        try #require(!initial.isVolatile)
        let store = SwiftDataMeetingStore(modelContainer: initial.container)
        let meeting = try await store.startMeeting(title: "Saved", inputContext: nil)
        let segment = TranscriptSegment(timestamp: .now, speaker: .me, text: "Resume")
        try await store.appendSegment(segment, to: meeting.id)
        try await store.markCaptureEnded(meetingID: meeting.id, at: meeting.startedAt.addingTimeInterval(30))
        try await store.savePartialSummary(meetingID: meeting.id, contextBrief: "Partial")

        let fallback = PersistenceContainer.make(at: url) { _, _ in
            throw CocoaError(.fileWriteOutOfSpace)
        }
        #expect(fallback.isVolatile)
        let files = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(files.contains("store.sqlite"))
        #expect(files.allSatisfy { !$0.contains(".broken-") })

        let reopened = PersistenceContainer.make(at: url)
        try #require(!reopened.isVolatile)
        let recovered = SwiftDataMeetingStore(modelContainer: reopened.container)
        let pending = await recovered.detail(for: meeting.id)
        #expect(pending?.meeting.summaryPending == true)
        #expect(pending?.meeting.contextBrief == "Partial")
        #expect(pending?.transcript.map(\.text) == ["Resume"])
        try await recovered.finalize(meetingID: meeting.id, decisions: [], actionItems: [], contextBrief: "Recovered")
        let detail = await recovered.detail(for: meeting.id)
        #expect(detail?.meeting.contextBrief == "Recovered")
        #expect(detail?.meeting.summaryPending == false)
        #expect(detail?.meeting.duration == 30)
    }

    @Test("A corrupt database and its sidecars share one recovery name")
    func corruptStore() throws {
        let url = try temporaryURL()
        let directory = url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: directory) }
        let data = Data(repeating: 0x8A, count: 4096)
        try data.write(to: url)
        try #require(PersistenceContainer.hasCorruption(at: url))
        for suffix in ["-wal", "-shm"] {
            try data.write(to: URL(fileURLWithPath: url.path + suffix))
        }
        try PersistenceContainer.quarantineStore(at: url)
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let backup = try #require(files.first {
            $0.hasPrefix("store.sqlite.broken-") && !$0.hasSuffix("-wal") && !$0.hasSuffix("-shm")
        })
        for suffix in ["", "-wal", "-shm"] {
            let saved = try Data(contentsOf: directory.appendingPathComponent(backup + suffix))
            #expect(saved == data)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
