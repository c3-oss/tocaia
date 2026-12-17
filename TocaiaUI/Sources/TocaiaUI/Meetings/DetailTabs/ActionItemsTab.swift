import SwiftUI
import TocaiaCore

public struct ActionItemsTab: View {
    private let items: [ActionItem]
    let onToggle: (ActionItem.ID, Bool) -> Void

    public init(
        detail: MeetingDetail,
        onToggle: @escaping (ActionItem.ID, Bool) -> Void = { _, _ in }
    ) {
        items = detail.actionItems
        self.onToggle = onToggle
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("meeting.section.action_items") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(items) { item in
                            HStack(alignment: .top, spacing: 10) {
                                Button {
                                    onToggle(item.id, !item.done)
                                } label: {
                                    Image(systemName: item.done ? "checkmark.square.fill" : "square")
                                        .foregroundStyle(item.done ? Color.accentColor : .secondary)
                                }
                                .buttonStyle(.plain)
                                Text(text(for: item))
                                    .font(.callout)
                                    .strikethrough(item.done)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func text(for item: ActionItem) -> String {
        if let assignee = item.assignee {
            return "\(assignee): \(item.text)"
        }
        return item.text
    }
}
