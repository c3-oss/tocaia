import SwiftUI
import TocaiaCore

public struct LinksTab: View {
    let detail: MeetingDetail

    public init(detail: MeetingDetail) {
        self.detail = detail
    }

    public var body: some View {
        ScrollView {
            MeetingLinksSection(links: detail.links)
                .padding(20)
        }
    }
}

struct MeetingLinksSection: View {
    let links: [LinkMention]

    var body: some View {
        SectionCard("meeting.section.links_mentioned") {
            VStack(spacing: 0) {
                ForEach(links) { link in
                    HStack(spacing: 12) {
                        OriginIcon(origin: link.origin, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(link.title)
                                .font(.callout)
                                .fontWeight(.medium)
                            Text(link.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let url = link.url {
                            Button {
                                NSWorkspace.shared.open(url)
                            } label: {
                                Image(systemName: "arrow.up.right.square")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 8)
                    if link.id != links.last?.id {
                        Divider()
                    }
                }
            }
        }
    }
}
