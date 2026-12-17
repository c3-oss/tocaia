import SwiftUI
import TocaiaCore

public struct RecentEventsList: View {
    let events: [DebugEvent]

    public init(events: [DebugEvent]) {
        self.events = events
    }

    private static let messageDisplayCap: Int = 120

    public var body: some View {
        VStack(spacing: 8) {
            ForEach(events) { event in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 12) {
                        Text(timeString(event.timestamp))
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(event.source)
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Circle()
                            .fill(statusColor(for: event.status))
                            .frame(width: 8, height: 8)
                        Text(statusLabel(for: event.status))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        if let latency = event.latencyMS {
                            Text("\(latency) ms")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .frame(width: 70, alignment: .trailing)
                        } else {
                            Spacer().frame(width: 70)
                        }
                    }
                    if !event.message.isEmpty {
                        Text(truncated(event.message))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                if event.id != events.last?.id {
                    Divider()
                }
            }
        }
    }

    private func truncated(_ text: String) -> String {
        guard text.count > Self.messageDisplayCap else { return text }
        return String(text.prefix(Self.messageDisplayCap)) + "…"
    }

    private func statusColor(for status: DebugEventStatus) -> Color {
        switch status {
        case .ok:       return .green
        case .warning:  return .orange
        case .error:    return .red
        case .info:     return .secondary
        }
    }

    private func statusLabel(for status: DebugEventStatus) -> LocalizedStringKey {
        switch status {
        case .ok:       return "debug.status.ok"
        case .warning:  return "debug.status.warning"
        case .error:    return "debug.status.error"
        case .info:     return "debug.status.info"
        }
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }
}
