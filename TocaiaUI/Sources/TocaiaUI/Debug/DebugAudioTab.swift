import SwiftUI
import TocaiaCore

public struct DebugAudioTab: View {
    @Environment(AppState.self) private var app
    @Bindable var model: DebugViewModel
    @State private var sources: [AudioSource] = []
    @State private var refreshTask: Task<Void, Never>?

    public init(model: DebugViewModel) {
        self.model = model
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("debug.audio.capture_route") {
                    captureStateRow
                    LabeledContent("debug.audio.microphone", value: deviceLabel(for: .microphone))
                    LabeledContent("debug.audio.system", value: deviceLabel(for: .system))
                    LabeledContent("debug.audio.sample_rate", value: sampleRateLabel)
                    LabeledContent("debug.audio.channels", value: channelsLabel)
                    LabeledContent("debug.audio.encoding", value: "Int16 (linear16)")
                }

                SectionCard("debug.audio.live_levels") {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("debug.mic_level").font(.callout)
                            AudioMeter(level: model.micLevel)
                            Text(meterCaption)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("debug.system_level").font(.callout)
                            AudioMeter(level: model.systemLevel)
                        }
                    }
                }
            }
            .padding(20)
        }
        .task(id: app.captureState) {
            sources = await app.audio.sources
        }
        .onAppear { startRefresh() }
        .onDisappear { stopRefresh() }
    }

    private var captureStateRow: some View {
        let (label, color): (LocalizedStringKey, Color) = {
            switch app.captureState {
            case .idle:                 return ("debug.audio.state.idle", .secondary)
            case .listening:            return ("debug.audio.state.listening", .green)
            case .paused:               return ("debug.audio.state.paused", .orange)
            case .processing:           return ("debug.audio.state.processing", .blue)
            case .suggestionAvailable:  return ("debug.audio.state.listening", .green)
            }
        }()
        return LabeledContent("debug.audio.running_state") {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(label).font(.callout).foregroundStyle(color)
            }
        }
    }

    private func deviceLabel(for kind: AudioSourceKind) -> String {
        sources.first(where: { $0.kind == kind })?.deviceName ?? "—"
    }

    private var sampleRateLabel: String {
        let pipeline = Int(TocaiaAudioFormat.realtimeSampleRate)
        let nativeFromMic = sources.first(where: { $0.kind == .microphone })?.deviceName
            .firstHzClause()
        let nativeFromSystem = sources.first(where: { $0.kind == .system })?.deviceName
            .firstHzClause()
        let native = nativeFromMic ?? nativeFromSystem ?? "—"
        return "\(pipeline) Hz pipeline · \(native) native"
    }

    private var channelsLabel: String {
        let mono = String(localized: "audio.format.channels.mono_suffix")
        return "\(TocaiaAudioFormat.realtimeChannels) \(mono)"
    }

    private var meterCaption: LocalizedStringKey {
        switch app.captureState {
        case .idle, .processing:        return "debug.audio.meters.idle"
        case .paused:                   return "debug.audio.meters.paused"
        case .listening,
             .suggestionAvailable:      return "debug.audio.meters.live"
        }
    }

    private func startRefresh() {
        stopRefresh()
        refreshTask = Task { @MainActor in
            while !Task.isCancelled {
                sources = await app.audio.sources
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func stopRefresh() {
        refreshTask?.cancel()
        refreshTask = nil
    }
}

private extension String {
    func firstHzClause() -> String? {
        let pattern = #"(\d+(?:\.\d+)?)\s?Hz"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []),
              let match = regex.firstMatch(in: self, options: [], range: NSRange(self.startIndex..., in: self)),
              let range = Range(match.range, in: self) else {
            return nil
        }
        return String(self[range])
    }
}
