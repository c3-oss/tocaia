import SwiftUI
import TocaiaCore

public struct MeetingRow: View {
    let meeting: Meeting
    let isSelected: Bool

    public init(meeting: Meeting, isSelected: Bool) {
        self.meeting = meeting
        self.isSelected = isSelected
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "calendar")
                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(meeting.title)
                    .font(.callout)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                Text(meeting.displaySubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if meeting.captureInterrupted || meeting.summaryPending {
                let warning: LocalizedStringKey = meeting.captureInterrupted
                    ? "meeting.capture_interrupted" : "meeting.summary_pending"
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.orange)
                    .accessibilityLabel(Text(warning))
                    .help(Text(warning))
            }
        }
        .padding(.vertical, 4)
    }
}

extension Meeting {
    var displaySubtitle: String {
        let dayPart = humanDayString(startedAt)
        let timePart = startedAt.formatted(.dateTime.hour().minute())
        let minutes = Int(duration / 60)
        return "\(dayPart), \(timePart) • \(minutes) min"
    }

    private func humanDayString(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return String(localized: "meeting.day.today")
        }
        if cal.isDateInYesterday(date) {
            return String(localized: "meeting.day.yesterday")
        }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
