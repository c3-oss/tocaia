import SwiftUI
import TocaiaCore

public struct DebugSTTTab: View {
    @Environment(AppState.self) private var app

    @State private var connections: [DebugSTTConnection] = []
    @State private var latency: Int = 0
    @State private var pollTask: Task<Void, Never>?
    @State private var lastEvent: DebugEvent?
    @State private var eventTask: Task<Void, Never>?

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("debug.stt.session") {
                    LabeledContent("debug.stt.provider", value: "OpenAI Realtime")
                    LabeledContent("debug.stt.endpoint", value: "wss://api.openai.com/v1/realtime?intent=transcription")
                    LabeledContent("debug.stt.encoding", value: encodingLabel)
                    LabeledContent("debug.stt.model", value: app.telemetry.sttModel)
                    LabeledContent("debug.stt.language", value: app.telemetry.language)
                    LabeledContent("debug.stt.latency", value: latencyLabel)
                }

                SectionCard("debug.stt.credential") {
                    LabeledContent(
                        "debug.stt.credential.state",
                        value: app.openAIConfigured
                            ? String(localized: "debug.stt.credential.configured")
                            : String(localized: "debug.stt.credential.missing")
                    )
                    Text("debug.stt.credential.note")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                SectionCard("debug.stt.connections") {
                    if connections.isEmpty {
                        Text("debug.network.no_stt_sessions")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(connections.enumerated()), id: \.element.id) { index, conn in
                                if index > 0 { Divider() }
                                connectionRow(conn)
                            }
                        }
                    }
                }

                SectionCard("debug.stt.last_event") {
                    if let event = lastEvent {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 10) {
                                Text(timeString(event.timestamp))
                                    .font(.system(.callout, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(event.source)
                                    .font(.callout)
                            }
                            Text(event.message)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(3)
                                .textSelection(.enabled)
                        }
                    } else {
                        Text("debug.stt.no_events_yet")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(20)
        }
        .onAppear { start() }
        .onDisappear { stop() }
    }

    private var encodingLabel: String {
        let mono = String(localized: "audio.format.channels.mono_suffix")
        return "linear16 · \(Int(TocaiaAudioFormat.realtimeSampleRate)) Hz · \(TocaiaAudioFormat.realtimeChannels) \(mono)"
    }

    private var latencyLabel: String {
        latency > 0 ? "\(latency) ms" : "—"
    }

    private func start() {
        stop()
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                connections = await app.telemetry.sttConnections
                latency = await app.telemetry.sttLatencyMS
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        eventTask = Task { @MainActor in
            for await event in app.telemetry.eventStream() {
                if event.source.hasPrefix("STT") {
                    lastEvent = event
                }
            }
        }
    }

    private func stop() {
        pollTask?.cancel();  pollTask = nil
        eventTask?.cancel(); eventTask = nil
    }

    private func connectionRow(_ conn: DebugSTTConnection) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(stateColor(conn.state))
                .frame(width: 8, height: 8)
            Text(conn.source)
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(stateLabel(conn.state))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let err = conn.lastError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.vertical, 6)
    }

    private func stateColor(_ state: DebugSTTConnection.State) -> Color {
        switch state {
        case .connected: return .green
        case .failed:    return .red
        case .idle:      return .secondary
        }
    }

    private func stateLabel(_ state: DebugSTTConnection.State) -> LocalizedStringKey {
        switch state {
        case .connected: return "debug.network.state.connected"
        case .failed:    return "debug.network.state.failed"
        case .idle:      return "debug.network.state.idle"
        }
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
