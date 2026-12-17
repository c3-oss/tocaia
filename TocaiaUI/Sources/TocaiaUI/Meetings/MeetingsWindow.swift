import SwiftUI
import TocaiaCore

public struct MeetingsWindow: View {
    @Environment(AppState.self) private var app
    @Environment(\.openSettings) private var openSettings
    @State private var model: MeetingsViewModel?

    public init() {}

    public var body: some View {
        Group {
            if let model {
                NavigationSplitView {
                    MeetingsSidebar(model: model)
                } detail: {
                    VStack(spacing: 0) {
                        if app.isStubMode {
                            StubModeBadge()
                                .padding(.horizontal, 20)
                                .padding(.top, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        MeetingStorageWarning()
                            .font(.callout)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        detail(for: model)
                    }
                }
            } else {
                Color.clear
            }
        }
        .task(id: app.activeOrStartingMeetingID) {
            if model == nil {
                model = MeetingsViewModel(
                    store: app.meetings,
                    activeMeetingID: { [app] in app.activeOrStartingMeetingID },
                    retryingSummaryID: { [app] in app.retryingSummaryID }
                )
            }
            await model?.load()
        }
    }

    @ViewBuilder
    private func detail(for model: MeetingsViewModel) -> some View {
        switch model.selection {
        case .now:
            MeetingsLiveView()
        case .meeting:
            if let detail = model.detail {
                if model.showsSummaryRecovery(chatConfigured: app.llmConfigured) {
                    summaryRecovery(for: detail.meeting, model: model)
                }
                MeetingDetailView(detail: detail) { itemID, done in
                    let meetingID = detail.meeting.id
                    Task { await model.setActionItemDone(itemID, done: done, in: meetingID) }
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("meeting.empty.select_one")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PaneBackground())
            }
        }
    }

    private func summaryRecovery(for meeting: Meeting, model: MeetingsViewModel) -> some View {
        let id = meeting.id
        let recovered = meeting.summaryRecovery == .generate && !model.summaryRetryFailed
        let message: LocalizedStringKey
        if !model.hasSummaryInput {
            message = "meeting.summary_missing_transcript"
        } else if !app.llmConfigured {
            message = "meeting.summary_requires_llm"
        } else if recovered {
            message = "meeting.recovered_transcript"
        } else {
            message = model.summaryRetryFailed ? "meeting.summary_retry_failed" : "meeting.summary_pending"
        }
        return HStack {
            Label(message, systemImage: "exclamationmark.circle")
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if model.hasSummaryInput && app.llmConfigured {
                if app.retryingSummaryID == id {
                    ProgressView().controlSize(.small)
                }
                let action: LocalizedStringKey = recovered ? "meeting.generate_summary" : "meeting.retry_summary"
                Button(action) {
                    Task { await model.retrySummary(for: id, using: app.retrySummary(for:)) }
                }
                .disabled(!model.canRetrySummary(for: id))
                .accessibilityIdentifier("meeting.retry_summary")
            } else if model.hasSummaryInput {
                Button("popover.settings") { openSettings() }
            }
        }
        .font(.callout)
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }
}
