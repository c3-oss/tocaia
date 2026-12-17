import SwiftUI
import TocaiaCore

public struct TranscriptView: View {
    let segments: [TranscriptSegment]

    public init(segments: [TranscriptSegment]) {
        self.segments = segments
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(segments) { segment in
                        TranscriptLine(segment)
                            .id(segment.id)
                    }
                }
                .padding(.vertical, 2)
            }
            .onChange(of: segments.last?.id) { _, newValue in
                guard let newValue else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    proxy.scrollTo(newValue, anchor: .bottom)
                }
            }
        }
        .frame(minHeight: 160)
    }
}

#Preview {
    TranscriptView(segments: MockData.transcriptBacklog)
        .padding()
        .frame(width: 640, height: 280)
}
