import SwiftUI
import TocaiaCore

public struct TranscriptTab: View {
    let detail: MeetingDetail

    public init(detail: MeetingDetail) {
        self.detail = detail
    }

    public var body: some View {
        if detail.transcript.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "doc.text")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("meeting.transcript.empty")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            SectionCard("meeting.section.transcript") {
                TranscriptView(segments: detail.transcript)
            }
            .padding(20)
        }
    }
}
