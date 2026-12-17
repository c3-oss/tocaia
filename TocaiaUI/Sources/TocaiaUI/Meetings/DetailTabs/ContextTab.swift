import SwiftUI
import TocaiaCore

public struct ContextTab: View {
    let detail: MeetingDetail

    public init(detail: MeetingDetail) {
        self.detail = detail
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("meeting.section.user_context") {
                    let value = detail.meeting.inputContext ?? ""
                    if value.isEmpty {
                        Text("meeting.user_context.empty")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(value)
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }

                SummaryBriefSection(brief: detail.meeting.contextBrief ?? "")

                SectionCard("meeting.section.participants") {
                    if detail.meeting.participants.isEmpty {
                        Text("meeting.no_participants")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        HStack(spacing: 8) {
                            ForEach(detail.meeting.participants, id: \.self) { person in
                                Text(person)
                                    .font(.callout)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }
}

struct SummaryBriefSection: View {
    let brief: String

    var body: some View {
        SectionCard("meeting.section.summary_brief") {
            if brief.isEmpty {
                Text("meeting.summary_brief.empty")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text(brief)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
    }
}
