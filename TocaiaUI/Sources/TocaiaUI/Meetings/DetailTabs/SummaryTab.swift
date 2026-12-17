import SwiftUI
import TocaiaCore

public struct SummaryTab: View {
    let detail: MeetingDetail

    public init(detail: MeetingDetail) {
        self.detail = detail
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if detail.meeting.summaryPending {
                    SummaryBriefSection(brief: detail.meeting.contextBrief ?? "")
                } else {
                    completedSummary
                }
                if !detail.meeting.summaryPending || !detail.links.isEmpty {
                    MeetingLinksSection(links: detail.links)
                }
            }
            .padding(20)
        }
    }

    @ViewBuilder
    private var completedSummary: some View {
        SectionCard("meeting.section.decisions") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(detail.decisions) { decision in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .foregroundStyle(.secondary)
                        Text(decision.text)
                            .font(.callout)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }

        SectionCard("meeting.section.action_items") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(detail.actionItems) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: item.done ? "checkmark.square.fill" : "square")
                            .foregroundStyle(item.done ? Color.accentColor : .secondary)
                        actionItemBody(item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func actionItemBody(_ item: ActionItem) -> some View {
        if let assignee = item.assignee {
            Text("\(assignee): \(item.text)")
                .font(.callout)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(item.text)
                .font(.callout)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
