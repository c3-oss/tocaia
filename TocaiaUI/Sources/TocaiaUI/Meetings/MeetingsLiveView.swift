import SwiftUI
import TocaiaCore

public struct MeetingsLiveView: View {
    @Environment(AppState.self) private var app
    @State private var session = LiveSessionViewModel()

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                MeetingControlBar()

                MeetingCaptureWarnings()
                    .font(.callout)

                SectionCard("section.audio_sources") {
                    VStack(spacing: 14) {
                        ForEach(session.sources) { source in
                            AudioSourceRow(
                                source: source,
                                level: source.kind == .microphone ? session.micLevel : session.systemLevel
                            )
                        }
                    }
                }

                if app.activeMeeting != nil {
                    SectionCard("section.live_transcript") {
                        TranscriptView(segments: session.segments)
                    }
                }

                ChipRow([
                    ("brain", "chip.model \(session.sttModel)" as LocalizedStringKey),
                    ("globe", "chip.language \(session.sttLanguage)" as LocalizedStringKey),
                    ("clock", "chip.latency \(session.sttLatencyMS) ms" as LocalizedStringKey),
                ])
                .padding(.top, 4)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(PaneBackground())
        .onChange(of: app.activeMeeting?.id, initial: true) { _, meetingID in
            session.start(
                audio: app.audio,
                transcript: app.transcript,
                telemetry: app.telemetry,
                isActive: meetingID != nil
            )
        }
        .onDisappear {
            session.stop()
        }
    }
}
