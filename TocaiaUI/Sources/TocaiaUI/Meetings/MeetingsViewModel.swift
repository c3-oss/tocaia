import Foundation
import Observation
import TocaiaCore

public enum MeetingsSelection: Hashable {
    case now
    case meeting(Meeting.ID)
}

@MainActor
@Observable
public final class MeetingsViewModel {
    public private(set) var meetings: [Meeting] = []
    public var query: String = ""
    public private(set) var selection: MeetingsSelection = .now
    public private(set) var detail: MeetingDetail?
    private(set) var summaryRetryFailed = false
    public var changeFailed = false

    private let store: any MeetingStore
    private let activeMeetingID: @MainActor () -> Meeting.ID?
    private let retryingSummaryID: @MainActor () -> Meeting.ID?
    @ObservationIgnored private var listRevision = 0
    @ObservationIgnored private var detailRevision = 0

    public init(
        store: any MeetingStore,
        activeMeetingID: @escaping @MainActor () -> Meeting.ID?,
        retryingSummaryID: @escaping @MainActor () -> Meeting.ID? = { nil }
    ) {
        self.store = store
        self.activeMeetingID = activeMeetingID
        self.retryingSummaryID = retryingSummaryID
    }

    public var filteredMeetings: [Meeting] {
        let active = activeMeetingID()
        let lower = query.lowercased()
        return meetings.filter { $0.id != active && (lower.isEmpty || matches(meeting: $0, query: lower)) }
    }

    private func matches(meeting: Meeting, query: String) -> Bool {
        if meeting.title.lowercased().contains(query) { return true }
        if meeting.participants.contains(where: { $0.lowercased().contains(query) }) { return true }
        if let context = meeting.inputContext?.lowercased(), context.contains(query) { return true }
        if let brief = meeting.contextBrief?.lowercased(), brief.contains(query) { return true }
        return false
    }

    public var selectedMeetingID: Meeting.ID? {
        if case .meeting(let id) = selection { return id }
        return nil
    }

    public func load() async {
        listRevision += 1
        let revision = listRevision
        let result = await store.listMeetings()
        guard revision == listRevision, !Task.isCancelled else { return }
        meetings = result
        await refreshDetail()
    }

    public func select(_ selection: MeetingsSelection?) async {
        let next = selection ?? .now
        if case .meeting(let id) = next, id == activeMeetingID() { return }
        if next != self.selection {
            detail = nil
            summaryRetryFailed = false
        }
        self.selection = next
        await refreshDetail()
    }

    public func refreshDetail() async {
        detailRevision += 1
        let revision = detailRevision
        guard let id = selectedMeetingID, id != activeMeetingID() else {
            detail = nil
            return
        }
        let result = await store.detail(for: id)
        guard revision == detailRevision, !Task.isCancelled else { return }
        detail = result
    }

    var hasSummaryInput: Bool {
        detail?.transcript.contains(where: \.hasFinalText) == true
    }

    func showsSummaryRecovery(chatConfigured: Bool) -> Bool {
        switch detail?.meeting.summaryRecovery {
        case .generate: chatConfigured && hasSummaryInput
        case .retry: true
        case nil: false
        }
    }

    func canRetrySummary(for id: Meeting.ID) -> Bool {
        retryingSummaryID() == nil && id != activeMeetingID()
            && selectedMeetingID == id && detail?.meeting.summaryPending == true && hasSummaryInput
    }

    func retrySummary(for id: Meeting.ID, using retry: @MainActor (Meeting.ID) async -> Bool) async {
        guard canRetrySummary(for: id) else { return }
        summaryRetryFailed = false
        let completed = await retry(id)
        await load()
        if selectedMeetingID == id { summaryRetryFailed = !completed }
    }

    public func setActionItemDone(_ itemID: ActionItem.ID, done: Bool, in meetingID: Meeting.ID) async {
        guard selectedMeetingID == meetingID, detail?.actionItems.contains(where: { $0.id == itemID }) == true else {
            return
        }
        do {
            try await store.setActionItemDone(itemID, done: done, in: meetingID)
            if selectedMeetingID == meetingID { await refreshDetail() }
        } catch {
            changeFailed = true
        }
    }

    public func rename(meetingID: Meeting.ID, to title: String) async {
        guard meetingID != activeMeetingID() else { return }
        do {
            try await store.renameMeeting(id: meetingID, to: title)
            await load()
        } catch {
            changeFailed = true
        }
    }

    func canDelete(_ id: Meeting.ID) -> Bool {
        id != activeMeetingID() && id != retryingSummaryID()
    }

    public func delete(meetingID: Meeting.ID) async {
        guard canDelete(meetingID) else { return }
        do {
            try await store.deleteMeeting(id: meetingID)
            if selectedMeetingID == meetingID { await select(.now) }
            await load()
        } catch {
            changeFailed = true
        }
    }
}
