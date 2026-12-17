import SwiftUI

struct MeetingCaptureWarnings: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Group {
            if app.resumeFailed {
                Label("meeting.resume_failed", systemImage: "exclamationmark.triangle.fill")
                    .accessibilityIdentifier("popover.resume_failed")
            } else if let startError = app.lastStartError {
                Label(startError, systemImage: "exclamationmark.triangle.fill")
                    .accessibilityIdentifier("popover.start_error")
            } else if app.captureDegraded {
                Label("popover.capture_degraded", systemImage: "waveform.badge.exclamationmark")
                    .accessibilityIdentifier("popover.capture_degraded")
            }
        }
        .foregroundStyle(.orange)
    }
}

struct MeetingStorageWarning: View {
    @Environment(AppState.self) private var app

    var body: some View {
        if app.storageDegraded {
            let message: LocalizedStringKey = app.storageIsVolatile
                ? "meeting.storage_volatile" : "meeting.storage_degraded"
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityIdentifier("popover.storage_degraded")
        }
    }
}
