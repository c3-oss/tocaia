import SwiftUI
import TocaiaCore

public struct DebugAgentTab: View {
    @Environment(AppState.self) private var app

    @State private var events: [DebugEvent] = []
    @State private var stream: Task<Void, Never>?

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("debug.agent.last_activity") {
                    if let latest = events.first {
                        lastActivityCard(latest)
                    } else {
                        Text("debug.agent.no_activity_yet")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                SectionCard("debug.agent.recent_activity") {
                    if events.isEmpty {
                        Text("debug.agent.no_activity_yet")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                                if index > 0 { Divider() }
                                eventRow(event)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .onAppear { start() }
        .onDisappear { stop() }
    }

    private func start() {
        stop()
        stream = Task { @MainActor in
            for await event in app.telemetry.eventStream() {
                guard event.source == "Agent" else { continue }
                events.insert(event, at: 0)
                if events.count > 50 {
                    events.removeLast(events.count - 50)
                }
            }
        }
    }

    private func stop() {
        stream?.cancel(); stream = nil
    }

    private func lastActivityCard(_ event: DebugEvent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Circle()
                    .fill(statusColor(event.status))
                    .frame(width: 8, height: 8)
                Text(timeString(event.timestamp))
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text(statusLabel(event.status))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let latency = event.latencyMS {
                    Text("\(latency) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Text(event.message)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func eventRow(_ event: DebugEvent) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(timeString(event.timestamp))
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
            Circle()
                .fill(statusColor(event.status))
                .frame(width: 8, height: 8)
                .padding(.top, 6)
            Text(event.message)
                .font(.callout)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let latency = event.latencyMS {
                Text("\(latency) ms")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func statusColor(_ status: DebugEventStatus) -> Color {
        switch status {
        case .ok:      return .green
        case .warning: return .orange
        case .error:   return .red
        case .info:    return .secondary
        }
    }

    private func statusLabel(_ status: DebugEventStatus) -> LocalizedStringKey {
        switch status {
        case .ok:      return "debug.status.ok"
        case .warning: return "debug.status.warning"
        case .error:   return "debug.status.error"
        case .info:    return "debug.status.info"
        }
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
