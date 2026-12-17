import Darwin
import Foundation
import SwiftData
import os

private let storeLog = Logger(subsystem: "app.tocaia.Tocaia", category: "meeting-store")

@ModelActor
public actor SwiftDataMeetingStore: MeetingStore, SuggestionFeedbackStore {
    private var inProgress: [Meeting.ID: CaptureLease] = [:]

    public func listMeetings() async -> [Meeting] {
        var descriptor = FetchDescriptor<MeetingRecord>(
            sortBy: [SortDescriptor(\.startedAt, order: .reverse)]
        )
        descriptor.includePendingChanges = true
        let records: [MeetingRecord]
        do {
            records = try modelContext.fetch(descriptor)
        } catch {
            storeLog.error("listMeetings fetch failed: \(String(describing: error), privacy: .private)")
            return []
        }
        return records.compactMap { CaptureLease.isActive($0) ? nil : $0.toDomain() }
    }

    public func detail(for meetingID: Meeting.ID) async -> MeetingDetail? {
        guard let record = try? fetchMeeting(id: meetingID) else { return nil }
        let transcript = record.segments
            .sorted { $0.timestamp < $1.timestamp }
            .map { $0.toDomain() }
        let screenshots = record.screenshots
            .sorted { $0.capturedAt < $1.capturedAt }
            .map { $0.toDomain() }
        return MeetingDetail(
            meeting: record.toDomain(capturing: inProgress[meetingID] != nil),
            decisions: record.decisions.map { $0.toDomain() },
            actionItems: record.actionItems
                .sorted { $0.text < $1.text }
                .map { $0.toDomain() },
            links: record.links.map { $0.toDomain() },
            transcript: transcript,
            screenshots: screenshots
        )
    }

    public func startMeeting(title: String, inputContext: String?) async throws -> Meeting {
        let trimmed = inputContext?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = (trimmed?.isEmpty ?? true) ? nil : trimmed
        let record = MeetingRecord(
            id: UUID(),
            title: title,
            startedAt: .now,
            inputContext: normalized
        )
        let lease = CaptureLease(id: record.id)
        record.captureOwnerPID = getpid()
        modelContext.insert(record)
        try save()
        inProgress[record.id] = lease
        return record.toDomain(capturing: true)
    }

    public func appendSegment(_ segment: TranscriptSegment, to meetingID: Meeting.ID) async throws {
        let meeting = try fetchMeeting(id: meetingID)
        let segmentID = segment.id
        let existingDescriptor = FetchDescriptor<TranscriptSegmentRecord>(
            predicate: #Predicate { $0.id == segmentID }
        )
        if let existing = try modelContext.fetch(existingDescriptor).first {
            guard existing.meeting?.id == meetingID else { throw MeetingStoreError.invalidOwner }
            guard !existing.isFinal || segment.isFinal else { return }
            existing.text = segment.text
            existing.isFinal = segment.isFinal
            existing.timestamp = segment.timestamp
        } else {
            let record = TranscriptSegmentRecord(segment)
            record.meeting = meeting
            modelContext.insert(record)
        }
        try save()
    }

    private func endCapture(_ meeting: MeetingRecord, at date: Date, summaryPending: Bool) {
        if meeting.endedAt == nil {
            meeting.captureInterrupted = inProgress[meeting.id] == nil
            meeting.endedAt = meeting.captureInterrupted ? meeting.estimatedCaptureEnd : date
            meeting.captureOwnerPID = nil
        }
        meeting.summaryPending = summaryPending
    }

    public func markCaptureEnded(meetingID: Meeting.ID, at date: Date, summaryPending: Bool) async throws {
        let meeting = try fetchMeeting(id: meetingID)
        guard meeting.endedAt == nil else { return }
        endCapture(meeting, at: date, summaryPending: summaryPending)
        try save()
        inProgress[meetingID] = nil
    }

    public func savePartialSummary(meetingID: Meeting.ID, contextBrief: String?) async throws {
        let meeting = try fetchMeeting(id: meetingID)
        guard meeting.endedAt == nil || meeting.summaryPending else { return }
        endCapture(meeting, at: .now, summaryPending: true)
        if let brief = contextBrief?.trimmingCharacters(in: .whitespacesAndNewlines), !brief.isEmpty {
            meeting.contextBrief = brief
        }
        if modelContext.hasChanges { try save() }
        inProgress[meetingID] = nil
    }

    public func finalize(
        meetingID: Meeting.ID,
        decisions: [Decision],
        actionItems: [ActionItem],
        contextBrief: String?
    ) async throws {
        let meeting = try fetchMeeting(id: meetingID)
        guard meeting.endedAt == nil || meeting.summaryPending else { return }
        endCapture(meeting, at: .now, summaryPending: false)
        meeting.contextBrief = contextBrief
        for decision in decisions {
            let record = DecisionRecord(decision)
            record.meeting = meeting
            modelContext.insert(record)
        }
        for item in actionItems {
            let record = ActionItemRecord(item)
            record.meeting = meeting
            modelContext.insert(record)
        }
        try save()
        inProgress[meetingID] = nil
    }

    public func setActionItemDone(_ itemID: ActionItem.ID, done: Bool, in meetingID: Meeting.ID) async throws {
        let itemUUID = itemID
        let descriptor = FetchDescriptor<ActionItemRecord>(
            predicate: #Predicate { $0.id == itemUUID }
        )
        guard let record = try modelContext.fetch(descriptor).first,
              let meeting = record.meeting, meeting.id == meetingID else { throw MeetingStoreError.invalidOwner }
        try checkCaptureOwner(meeting)
        record.done = done
        try save()
    }

    public func renameMeeting(id: Meeting.ID, to title: String) async throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let record = try fetchMeeting(id: id)
        record.title = trimmed
        try save()
    }

    public func deleteMeeting(id: Meeting.ID) async throws {
        let record = try fetchMeeting(id: id)
        let directories = Set(record.screenshots.compactMap { shot -> URL? in
            guard let path = shot.imagePath else { return nil }
            let directory = URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL
            return directory.lastPathComponent == id.uuidString ? directory : nil
        })
        try deleteSuggestionFeedback(for: id)
        modelContext.delete(record)
        try save()
        inProgress[id] = nil

        for directory in directories {
            do {
                try FileManager.default.removeItem(at: directory)
            } catch CocoaError.fileNoSuchFile {
                continue
            } catch {
                storeLog.error("Could not remove screenshot directory for deleted meeting")
            }
        }
    }

    public func appendScreenshot(_ screenshot: MeetingScreenshot, to meetingID: Meeting.ID) async throws {
        let meeting = try fetchMeeting(id: meetingID)
        let record = ScreenshotRecord(screenshot)
        record.meeting = meeting
        modelContext.insert(record)
        try save()
    }

    public func appendLink(_ link: LinkMention, to meetingID: Meeting.ID) async throws {
        let meeting = try fetchMeeting(id: meetingID)
        if let url = link.url?.absoluteString,
           meeting.links.contains(where: { $0.urlString == url }) {
            return
        }
        let record = LinkMentionRecord(link)
        record.meeting = meeting
        modelContext.insert(record)
        try save()
    }

    public func recordAcceptedSuggestion(_ suggestion: Suggestion, meetingID: Meeting.ID?) async throws {
        if let meetingID {
            _ = try fetchMeeting(id: meetingID)
        }
        let suggestionID = suggestion.id
        let descriptor = FetchDescriptor<SuggestionFeedbackRecord>(
            predicate: #Predicate { $0.suggestionID == suggestionID }
        )
        if let existing = try modelContext.fetch(descriptor).first(where: { $0.meetingID == meetingID && !$0.isLegacyAggregate }) {
            existing.acceptedAt = .now
            existing.originRaw = suggestion.origin.rawValue
            existing.title = suggestion.title
            existing.body = suggestion.body
            existing.reason = suggestion.reason
            existing.badge = suggestion.badge
            existing.primaryURLString = suggestion.primaryURL?.absoluteString
        } else {
            let record = SuggestionFeedbackRecord(SuggestionFeedback(suggestion: suggestion, meetingID: meetingID))
            modelContext.insert(record)
        }
        try save()
    }

    private func feedbackRecords() throws -> [SuggestionFeedbackRecord] {
        let descriptor = FetchDescriptor<SuggestionFeedbackRecord>(
            sortBy: [SortDescriptor(\.acceptedAt, order: .reverse)]
        )
        return try modelContext.fetch(descriptor)
    }

    public func acceptedSuggestionDigest(limit: Int) async -> SuggestionPreferenceDigest {
        do {
            let items = try feedbackRecords().compactMap(\.reusableFeedback)
            return SuggestionConsolidation.digest(items, limit: limit)
        } catch {
            storeLog.error("acceptedSuggestionDigest fetch failed: \(String(describing: error), privacy: .private)")
            return SuggestionPreferenceDigest()
        }
    }

    public func consolidateAcceptedFeedback(maxRetained: Int) async {
        let records: [SuggestionFeedbackRecord]
        do {
            records = try feedbackRecords()
        } catch {
            storeLog.error("consolidateAcceptedFeedback fetch failed: \(String(describing: error), privacy: .private)")
            return
        }
        let kept = SuggestionConsolidation.consolidate(records.compactMap(\.reusableFeedback), maxRetained: maxRetained)
        let byID = Dictionary(uniqueKeysWithValues: kept.map { ($0.id, $0) })
        for record in records {
            guard let representative = byID[record.id] else {
                modelContext.delete(record)
                continue
            }
            if record.acceptCount != representative.acceptCount {
                record.acceptCount = representative.acceptCount
            }
        }
        if modelContext.hasChanges {
            do {
                try save()
            } catch {
                storeLog.error("Could not save consolidated feedback")
            }
        }
    }

    private func save() throws {
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    private func fetchMeeting(id: Meeting.ID) throws -> MeetingRecord {
        let meetingID = id
        let descriptor = FetchDescriptor<MeetingRecord>(
            predicate: #Predicate { $0.id == meetingID }
        )
        guard let meeting = try modelContext.fetch(descriptor).first else {
            throw MeetingStoreError.missingMeeting
        }
        try checkCaptureOwner(meeting)
        return meeting
    }

    private func checkCaptureOwner(_ meeting: MeetingRecord) throws {
        if inProgress[meeting.id] == nil && CaptureLease.isActive(meeting) {
            throw MeetingStoreError.activeMeeting
        }
    }

    private func deleteSuggestionFeedback(for meetingID: Meeting.ID) throws {
        let descriptor = FetchDescriptor<SuggestionFeedbackRecord>(
            predicate: #Predicate { $0.meetingID == meetingID || ($0.meetingID == nil && $0.acceptCount > 1) }
        )
        let records = try modelContext.fetch(descriptor)
        for record in records {
            modelContext.delete(record)
        }
    }
}

private extension SuggestionFeedbackRecord {
    var isLegacyAggregate: Bool { meetingID == nil && acceptCount > 1 }

    var reusableFeedback: SuggestionFeedback? {
        isLegacyAggregate ? nil : toDomain()
    }
}

private final class CaptureLease {
    // Two stores can share a process, and a PID can survive the store that started capture.
    private static let localIDs = OSAllocatedUnfairLock(initialState: Set<Meeting.ID>())
    private let id: Meeting.ID

    init(id: Meeting.ID) {
        self.id = id
        _ = Self.localIDs.withLock { $0.insert(id) }
    }

    deinit {
        let id = self.id
        _ = Self.localIDs.withLock { $0.remove(id) }
    }

    static func isActive(_ meeting: MeetingRecord) -> Bool {
        guard meeting.endedAt == nil, let pid = meeting.captureOwnerPID, pid > 0 else { return false }
        if pid == getpid() {
            let id = meeting.id
            return localIDs.withLock { $0.contains(id) }
        }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        if proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size {
            let startedAt = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
            return info.pbi_uid == geteuid() && startedAt <= meeting.startedAt.timeIntervalSince1970
        }
        // macOS can expose the owner through short BSD info even when full info returns EPERM.
        var owner = proc_bsdshortinfo()
        let ownerSize = Int32(MemoryLayout.size(ofValue: owner))
        if proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &owner, ownerSize) == ownerSize {
            return owner.pbsi_uid == geteuid()
        }
        return Darwin.kill(pid, 0) == 0 || errno != ESRCH
    }
}
