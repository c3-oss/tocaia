import SwiftUI
import TocaiaCore

public enum MeetingDetailTab: Hashable {
    case summary, transcript, actions, links, screenshots, context
}

public struct MeetingDetailView: View {
    let detail: MeetingDetail
    let onToggleActionItem: (ActionItem.ID, Bool) -> Void
    @State private var tab: MeetingDetailTab = .summary

    public init(
        detail: MeetingDetail,
        onToggleActionItem: @escaping (ActionItem.ID, Bool) -> Void = { _, _ in }
    ) {
        self.detail = detail
        self.onToggleActionItem = onToggleActionItem
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(20)
                .padding(.bottom, 0)

            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(PaneBackground())
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
                    )
                Image(systemName: "calendar")
                    .font(.system(size: 18))
                    .foregroundStyle(.primary)
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(detail.meeting.title)
                    .font(.title2).fontWeight(.semibold)
                Text(detail.meeting.displaySubtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if detail.meeting.captureInterrupted {
                    let message: LocalizedStringKey = detail.transcript.contains(where: \.hasFinalText)
                        ? "meeting.capture_interrupted" : "meeting.capture_interrupted_no_speech"
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("", selection: $tab) {
                Text("meeting.tab.summary").tag(MeetingDetailTab.summary)
                Text("meeting.tab.transcript").tag(MeetingDetailTab.transcript)
                Text("meeting.tab.actions").tag(MeetingDetailTab.actions)
                Text("meeting.tab.links").tag(MeetingDetailTab.links)
                Text("meeting.tab.screenshots").tag(MeetingDetailTab.screenshots)
                Text("meeting.tab.context").tag(MeetingDetailTab.context)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            switch tab {
            case .summary:    SummaryTab(detail: detail)
            case .transcript: TranscriptTab(detail: detail)
            case .actions:
                ActionItemsTab(detail: detail, onToggle: onToggleActionItem)
                    .id(detail.meeting.id)
            case .links:      LinksTab(detail: detail)
            case .screenshots: ScreenshotsTab(detail: detail)
            case .context:
                ContextTab(detail: detail)
                    .id(detail.meeting.id)
            }
        }
    }
}
