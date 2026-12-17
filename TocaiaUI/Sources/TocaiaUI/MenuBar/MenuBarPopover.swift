import SwiftUI
import TocaiaCore
import KeyboardShortcuts

public struct MenuBarPopover: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @State private var recent: [Suggestion] = []
    @AppStorage(DebugVisibility.storageKey) private var debugEnabled: Bool = false

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerCard

            MeetingCaptureWarnings()
                .font(.caption)
                .padding(.horizontal, 4)
            MeetingStorageWarning()
                .font(.caption)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 4) {
                Text("popover.recent_suggestions")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .padding(.top, 2)

                VStack(spacing: 0) {
                    ForEach(recent.prefix(3)) { suggestion in
                        SuggestionPreviewRow(suggestion) {
                            if let url = suggestion.primaryURL {
                                dismissAndOpenURL(url)
                            }
                        }
                        if suggestion.id != recent.prefix(3).last?.id {
                            Divider()
                                .padding(.horizontal, 8)
                        }
                    }
                }
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                )
            }

            Divider()

            VStack(spacing: 2) {
                popoverButton(title: "popover.meeting_review", systemImage: "calendar.badge.clock") {
                    dismissAndOpenWindow(id: "meetings")
                }
                if debugEnabled {
                    popoverButton(title: "popover.debug_panel", systemImage: "ladybug") {
                        dismissAndOpenWindow(id: "debug")
                    }
                }
                popoverButton(title: "popover.hide_all", systemImage: "eye.slash", trailing: app.isStubMode ? nil : .hideAll) {
                    dismissAndHideAll()
                }
                stealthToggleButton
                settingsButton
            }

            Divider()

            popoverButton(title: "popover.quit", systemImage: "power", shortcutGlyphs: "⌘Q") {
                NSApp.terminate(nil)
            }
        }
        .padding(14)
        .frame(width: 360)
        .task(id: app.activeMeeting?.id) {
            recent = []
            let updates = app.suggestions.stream()
            let snapshot = await app.suggestions.recent
            guard !Task.isCancelled else { return }
            recent = Array(snapshot.prefix(3))
            for await suggestion in updates {
                guard !Task.isCancelled else { return }
                recent.removeAll { $0.id == suggestion.id }
                recent.insert(suggestion, at: 0)
                recent = Array(recent.prefix(3))
            }
        }
    }

    @ViewBuilder
    private var stealthToggleButton: some View {
        let stealth = app.hideAll.isStealth
        Button {
            app.hideAll.setStealth(!app.hideAll.isStealth)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: stealth ? "rectangle.dashed.and.paperclip" : "rectangle.and.text.magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(stealth ? Color.orange : .secondary)
                    .frame(width: 18)
                Text(stealth ? "popover.stealth.on" : "popover.stealth.off")
                    .font(.callout)
                    .foregroundStyle(.primary)
                Spacer()
                if stealth {
                    Text("popover.stealth.badge")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.18))
                        .foregroundStyle(Color.orange)
                        .clipShape(Capsule())
                }
            }
        }
        .buttonStyle(.popoverRow)
    }

    @ViewBuilder
    private var headerCard: some View {
        if app.activeMeeting != nil {
            StatusBanner(
                state: app.captureState,
                meetingTitle: app.activeMeetingTitle,
                meetingStartedAt: app.activeMeetingStartedAt ?? .now,
                layout: .compact,
                onAddKey: app.hasTranscriptionCredentials ? nil : { dismissAndOpenSettings() },
                onToggle: { app.togglePause() }
            )
        } else if app.hasTranscriptionCredentials {
            idleCard(
                tint: .secondary,
                title: "popover.idle.ready.title",
                cta: "popover.idle.ready.cta"
            ) {
                dismissAndOpenWindow(id: "meetings")
            }
        } else {
            idleNoKeyCard
        }
    }

    @ViewBuilder
    private func idleCard(
        tint: Color,
        title: LocalizedStringKey,
        cta: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(tint)
                .frame(width: 10, height: 10)
                .overlay(
                    Circle()
                        .stroke(tint.opacity(0.25), lineWidth: 4)
                        .blur(radius: 0.5)
                )
            Text(title)
                .font(.headline)
                .fontWeight(.semibold)
            Spacer(minLength: 12)
            Button(cta, action: action)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var idleNoKeyCard: some View {
        HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(Color.orange)
                .frame(width: 10, height: 10)
                .overlay(
                    Circle()
                        .stroke(Color.orange.opacity(0.25), lineWidth: 4)
                        .blur(radius: 0.5)
                )
            Text("popover.idle.no_key.title")
                .font(.headline)
                .fontWeight(.semibold)
            Spacer(minLength: 12)
            Button("popover.idle.no_key.cta") {
                dismissAndOpenSettings()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var settingsButton: some View {
        Button {
            dismissAndOpenSettings()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text("popover.settings")
                    .font(.callout)
                    .foregroundStyle(.primary)
                Spacer()
                KeyboardShortcutHint("⌘,")
            }
        }
        .buttonStyle(.popoverRow)
    }

    private func dismissPopover(and action: @escaping () -> Void) {
        dismiss()
        action()
    }

    private func dismissAndOpenWindow(id: String) {
        dismissPopover {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: id)
        }
    }

    private func dismissAndOpenSettings() {
        dismissPopover {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
    }

    private func dismissAndHideAll() {
        dismissPopover {
            app.hideAll.hideAll()
        }
    }

    private func dismissAndOpenURL(_ url: URL) {
        dismissPopover {
            NSApp.activate(ignoringOtherApps: true)
            NSWorkspace.shared.open(url)
        }
    }

    @ViewBuilder
    private func popoverButton(
        title: LocalizedStringKey,
        systemImage: String,
        trailing: KeyboardShortcuts.Name? = nil,
        shortcutGlyphs: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(title)
                    .font(.callout)
                    .foregroundStyle(.primary)
                Spacer()
                if let trailing, let shortcut = KeyboardShortcuts.getShortcut(for: trailing) {
                    KeyboardShortcutHint(shortcut.description)
                } else if let shortcutGlyphs {
                    KeyboardShortcutHint(shortcutGlyphs)
                }
            }
        }
        .buttonStyle(.popoverRow)
        .if(shortcutGlyphs == "⌘Q") { view in
            view.keyboardShortcut("q", modifiers: [.command])
        }
    }
}
