import Foundation

public enum MeetingStoreError: Error, Equatable {
    case activeMeeting
    case missingMeeting
    case invalidOwner
}

public protocol MeetingStore: AnyObject, Sendable {
    func listMeetings() async -> [Meeting]
    func detail(for meetingID: Meeting.ID) async -> MeetingDetail?

    func startMeeting(title: String, inputContext: String?) async throws -> Meeting
    func appendSegment(_ segment: TranscriptSegment, to meetingID: Meeting.ID) async throws
    func markCaptureEnded(meetingID: Meeting.ID, at date: Date, summaryPending: Bool) async throws
    func savePartialSummary(meetingID: Meeting.ID, contextBrief: String?) async throws
    func finalize(
        meetingID: Meeting.ID,
        decisions: [Decision],
        actionItems: [ActionItem],
        contextBrief: String?
    ) async throws
    func setActionItemDone(_ itemID: ActionItem.ID, done: Bool, in meetingID: Meeting.ID) async throws

    func renameMeeting(id: Meeting.ID, to title: String) async throws
    func deleteMeeting(id: Meeting.ID) async throws
    func appendScreenshot(_ screenshot: MeetingScreenshot, to meetingID: Meeting.ID) async throws
    func appendLink(_ link: LinkMention, to meetingID: Meeting.ID) async throws
}

public extension MeetingStore {
    func markCaptureEnded(meetingID: Meeting.ID, at date: Date) async throws {
        try await markCaptureEnded(meetingID: meetingID, at: date, summaryPending: true)
    }
}

public actor StubMeetingStore: MeetingStore {
    private final class Entry {
        var source: Meeting
        var endedAt: Date?
        var finalized = true
        var contextBrief: String?
        var decisions: [Decision]
        var actionItems: [ActionItem]
        var links: [LinkMention]
        var transcript: [TranscriptSegment]
        var screenshots: [MeetingScreenshot]

        init(_ detail: MeetingDetail) {
            source = detail.meeting
            contextBrief = detail.meeting.contextBrief
            decisions = detail.decisions
            actionItems = detail.actionItems
            links = detail.links
            transcript = detail.transcript
            screenshots = detail.screenshots
        }

        var meeting: Meeting {
            guard let endedAt else { return source }
            return Meeting(
                id: source.id,
                title: source.title,
                startedAt: source.startedAt,
                duration: max(0, endedAt.timeIntervalSince(source.startedAt)),
                participants: source.participants,
                inputContext: source.inputContext,
                contextBrief: contextBrief,
                summaryRecovery: finalized ? nil : .retry
            )
        }
    }

    private var entries = MockData.meetingDetails.mapValues(Entry.init)
    private var history = MockData.meetings.map(\.id)

    public init() {}

    private func requireEntry(_ id: Meeting.ID) throws -> Entry {
        guard let entry = entries[id] else { throw MeetingStoreError.missingMeeting }
        return entry
    }

    public func listMeetings() async -> [Meeting] {
        history.compactMap { entries[$0]?.meeting }
    }

    public func detail(for meetingID: Meeting.ID) async -> MeetingDetail? {
        guard let entry = entries[meetingID] else { return nil }
        return MeetingDetail(
            meeting: entry.meeting,
            decisions: entry.decisions,
            actionItems: entry.actionItems,
            links: entry.links,
            transcript: entry.transcript,
            screenshots: entry.screenshots
        )
    }

    public func startMeeting(title: String, inputContext: String?) async throws -> Meeting {
        let meeting = Meeting(title: title, startedAt: .now, duration: 0, inputContext: inputContext)
        let entry = Entry(MeetingDetail(meeting: meeting))
        entry.finalized = false
        entries[meeting.id] = entry
        return meeting
    }

    public func appendSegment(_ segment: TranscriptSegment, to meetingID: Meeting.ID) async throws {
        let entry = try requireEntry(meetingID)
        if let index = entry.transcript.firstIndex(where: { $0.id == segment.id }) {
            guard !entry.transcript[index].isFinal || segment.isFinal else { return }
            entry.transcript[index] = segment
        } else {
            entry.transcript.append(segment)
        }
    }

    private func endCapture(_ entry: Entry, at date: Date, summaryPending: Bool = true) {
        guard !entry.finalized, entry.endedAt == nil else { return }
        entry.endedAt = date
        entry.finalized = !summaryPending
        history.insert(entry.source.id, at: 0)
    }

    public func markCaptureEnded(meetingID: Meeting.ID, at date: Date, summaryPending: Bool) async throws {
        endCapture(try requireEntry(meetingID), at: date, summaryPending: summaryPending)
    }

    public func savePartialSummary(meetingID: Meeting.ID, contextBrief: String?) async throws {
        let entry = try requireEntry(meetingID)
        guard !entry.finalized else { return }
        endCapture(entry, at: .now)
        if let brief = contextBrief?.trimmingCharacters(in: .whitespacesAndNewlines), !brief.isEmpty {
            entry.contextBrief = brief
        }
    }

    public func finalize(
        meetingID: Meeting.ID,
        decisions: [Decision],
        actionItems: [ActionItem],
        contextBrief: String?
    ) async throws {
        let entry = try requireEntry(meetingID)
        guard !entry.finalized else { return }
        endCapture(entry, at: .now)
        entry.decisions = decisions
        entry.actionItems = actionItems
        entry.contextBrief = contextBrief
        entry.finalized = true
    }

    public func setActionItemDone(_ itemID: ActionItem.ID, done: Bool, in meetingID: Meeting.ID) async throws {
        let entry = try requireEntry(meetingID)
        guard let index = entry.actionItems.firstIndex(where: { $0.id == itemID }) else {
            throw MeetingStoreError.invalidOwner
        }
        entry.actionItems[index].done = done
    }

    public func renameMeeting(id: Meeting.ID, to title: String) async throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try requireEntry(id).source.title = trimmed
    }

    public func deleteMeeting(id: Meeting.ID) async throws {
        guard entries.removeValue(forKey: id) != nil else { throw MeetingStoreError.missingMeeting }
        history.removeAll { $0 == id }
    }

    public func appendScreenshot(_ screenshot: MeetingScreenshot, to meetingID: Meeting.ID) async throws {
        try requireEntry(meetingID).screenshots.append(screenshot)
    }

    public func appendLink(_ link: LinkMention, to meetingID: Meeting.ID) async throws {
        let entry = try requireEntry(meetingID)
        if let url = link.url, entry.links.contains(where: { $0.url == url }) { return }
        entry.links.append(link)
    }
}
