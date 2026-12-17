import SwiftUI
import TocaiaCore
import KeyboardShortcuts
import ServiceManagement
import os

public enum SettingsTab: Hashable {
    case general, audio, capture, screenCapture, ai, mcp, shortcuts, privacy
}

public struct SettingsRoot: View {
    @Environment(AppState.self) private var app
    @State private var selected: SettingsTab = .general

    public init() {}

    public var body: some View {
        TabView(selection: $selected) {
            GeneralSettings()
                .tabItem { Label("settings.tab.general", systemImage: "gear") }
                .tag(SettingsTab.general)

            AudioSettings()
                .tabItem { Label("settings.tab.audio", systemImage: "mic.fill") }
                .tag(SettingsTab.audio)

            CaptureSettings(ui: app.configStore.current.ui)
                .tabItem { Label("settings.tab.capture", systemImage: "waveform") }
                .tag(SettingsTab.capture)

            ScreenCaptureSettings()
                .tabItem { Label("settings.tab.screen_capture", systemImage: "display") }
                .tag(SettingsTab.screenCapture)

            AIToolsSettings()
                .tabItem { Label("settings.tab.ai", systemImage: "sparkles") }
                .tag(SettingsTab.ai)

            MCPServersSettings()
                .tabItem { Label("settings.tab.mcp", systemImage: "wrench.and.screwdriver") }
                .tag(SettingsTab.mcp)

            ShortcutsSettings()
                .tabItem { Label("settings.tab.shortcuts", systemImage: "keyboard") }
                .tag(SettingsTab.shortcuts)

            PrivacySettings()
                .tabItem { Label("settings.tab.privacy", systemImage: "lock.shield") }
                .tag(SettingsTab.privacy)
        }
        .safeAreaInset(edge: .top) {
            if app.isStubMode {
                StubModeBadge().padding(.horizontal, 20)
            }
        }
        .frame(width: 620, height: 460)
    }
}

private struct GeneralSettings: View {
    @Environment(AppState.self) private var app
    @AppStorage(TocaiaAppearance.storageKey) private var appearance: String = TocaiaAppearance.system.rawValue
    @AppStorage(DebugVisibility.storageKey) private var debugEnabled: Bool = false
    @State private var launchAtLogin = false
    @State private var launchAtLoginError: String?

    private static let log = Logger(subsystem: "app.tocaia.Tocaia", category: "settings.launch_at_login")

    var body: some View {
        Form {
            Section("settings.appearance") {
                let mode = app.isStubMode ? Binding.constant(TocaiaAppearance.system.rawValue) : $appearance
                Picker("settings.appearance.mode", selection: mode) {
                    Text("settings.appearance.system").tag(TocaiaAppearance.system.rawValue)
                    Text("settings.appearance.light").tag(TocaiaAppearance.light.rawValue)
                    Text("settings.appearance.dark").tag(TocaiaAppearance.dark.rawValue)
                }
            }
            Section("settings.startup") {
                Toggle("settings.launch_at_login", isOn: Binding(get: { launchAtLogin }, set: { setLaunchAtLogin($0) }))
                    .toggleStyle(.switch)
                if let message = launchAtLoginError {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Section("settings.advanced") {
                Toggle("settings.debug.enable", isOn: app.isStubMode ? .constant(false) : $debugEnabled)
                    .toggleStyle(.switch)
                Text("settings.debug.help")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .disabled(app.isStubMode)
        .onAppear {
            guard !app.isStubMode else { return }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func setLaunchAtLogin(_ shouldRegister: Bool) {
        guard !app.isStubMode else { return }
        let service = SMAppService.mainApp
        do {
            if shouldRegister {
                try service.register()
            } else {
                try service.unregister()
            }
            launchAtLogin = shouldRegister
            launchAtLoginError = nil
        } catch {
            Self.log.error("Failed to update launchAtLogin: \(String(describing: error), privacy: .public)")
            launchAtLoginError = String(localized: "settings.launch_at_login.error")
            launchAtLogin = service.status == .enabled
        }
    }
}

private struct CaptureSettings: View {
    @Environment(AppState.self) private var app
    @State private var cardCorner: String
    @State private var language: String?
    @State private var autoDismissSeconds: Double
    @State private var persistenceError: String?

    init(ui: ConfigFileStore.Config.UI) {
        _cardCorner = State(initialValue: ui.suggestionCardCorner)
        _language = State(initialValue: ui.language)
        _autoDismissSeconds = State(initialValue: ui.suggestionAutoDismissSeconds)
    }

    var body: some View {
        Form {
            Section("settings.language") {
                Picker("settings.language", selection: $language) {
                    Text("settings.language.system").tag(String?.none)
                    Text("settings.language.en").tag(String?.some("en"))
                    Text("settings.language.pt_br").tag(String?.some("pt-BR"))
                }
                .onChange(of: language) { _, newValue in
                    do {
                        try app.saveLanguage(newValue)
                        persistenceError = nil
                    } catch {
                        persistenceError = String(
                            format: String(localized: "settings.config.error.save_failed"),
                            String(describing: error)
                        )
                    }
                }
            }
            Section("settings.stt") {
                LabeledContent("settings.stt_provider", value: "OpenAI Realtime (\(RealtimeSessionConfig.defaultTranscriptionModel))")
                Text("settings.stt.cloud_disclosure")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("settings.card") {
                Picker("settings.card_position", selection: $cardCorner) {
                    Text("settings.corner.top_leading").tag(SuggestionCorner.topLeading.rawValue)
                    Text("settings.corner.top_trailing").tag(SuggestionCorner.topTrailing.rawValue)
                    Text("settings.corner.bottom_leading").tag(SuggestionCorner.bottomLeading.rawValue)
                    Text("settings.corner.bottom_trailing").tag(SuggestionCorner.bottomTrailing.rawValue)
                }
                .onChange(of: cardCorner) { _, newValue in
                    do {
                        try app.configStore.update { $0.ui.suggestionCardCorner = newValue }
                        persistenceError = nil
                    } catch {
                        persistenceError = String(
                            format: String(localized: "settings.config.error.save_failed"),
                            String(describing: error)
                        )
                    }
                }
                Stepper(
                    value: $autoDismissSeconds,
                    in: ConfigFileStore.Config.UI.minAutoDismissSeconds...ConfigFileStore.Config.UI.maxAutoDismissSeconds,
                    step: 1
                ) {
                    LabeledContent("settings.card_auto_dismiss") {
                        Text(String(format: String(localized: "settings.card_auto_dismiss.value"), Int(autoDismissSeconds)))
                    }
                }
                .onChange(of: autoDismissSeconds) { _, newValue in
                    let clamped = ConfigFileStore.Config.UI.clampDuration(newValue)
                    if clamped != newValue {
                        autoDismissSeconds = clamped
                        return
                    }
                    do {
                        try app.configStore.update { $0.ui.suggestionAutoDismissSeconds = clamped }
                        persistenceError = nil
                    } catch {
                        persistenceError = String(
                            format: String(localized: "settings.config.error.save_failed"),
                            String(describing: error)
                        )
                    }
                }
                Text("settings.card_auto_dismiss.hint")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let persistenceError {
                Section {
                    Text(persistenceError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}

private struct AudioSettings: View {
    @Environment(AppState.self) private var app
    @State private var sources: [AudioSource] = []

    var body: some View {
        Form {
            Section("section.audio.devices") {
                LabeledContent("section.audio.microphone_device", value: deviceLabel(for: .microphone))
                LabeledContent("section.audio.system_audio_route", value: String(localized: "audio.route.process_tap"))
            }
            Section("section.audio.format") {
                let monoSuffix = String(localized: "audio.format.channels.mono_suffix")
                LabeledContent("audio.format.sample_rate", value: "\(Int(TocaiaAudioFormat.realtimeSampleRate)) Hz")
                LabeledContent("audio.format.channels", value: "\(TocaiaAudioFormat.realtimeChannels) \(monoSuffix)")
                LabeledContent("audio.format.encoding", value: "linear16")
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .task {
            sources = await app.audio.sources
        }
    }

    private func deviceLabel(for kind: AudioSourceKind) -> String {
        sources.first(where: { $0.kind == kind })?.deviceName ?? "—"
    }
}

private struct ScreenCaptureSettings: View {
    @Environment(AppState.self) private var app
    @AppStorage("tocaia.screen.vision") private var visionEnabled: Bool = false
    @State private var screenPermission: PermissionGrant = .undetermined

    var body: some View {
        Form {
            Section("section.screen.vision") {
                let vision = app.isStubMode ? Binding.constant(false) : $visionEnabled
                LeadingSwitchRow(
                    "section.screen.enable_vision",
                    help: "section.screen.vision_help",
                    isOn: vision
                )
                .disabled(app.isStubMode)
                if vision.wrappedValue && screenPermission != .granted {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("section.screen.vision_needs_permission")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("settings.open_system_settings") {
                            app.permissions.openSystemSettings(for: .screenCapture)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .task(id: app.permissionsRevision) {
            let statuses = await app.permissions.statuses
            screenPermission = statuses
                .first(where: { $0.kind == .screenCapture })?.grant ?? .undetermined
        }
    }
}

private struct ShortcutsSettings: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Form {
            Section("settings.global_shortcuts") {
                if app.isStubMode {
                    LabeledContent("settings.shortcuts.hide_all", value: "—")
                    LabeledContent("settings.shortcuts.mark_suggestion_useful", value: "—")
                } else {
                    KeyboardShortcuts.Recorder("settings.shortcuts.hide_all", name: .hideAll)
                    KeyboardShortcuts.Recorder("settings.shortcuts.mark_suggestion_useful", name: .acceptSuggestion)
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
    }
}

private struct PrivacySettings: View {
    @Environment(AppState.self) private var app
    @State private var statuses: [PermissionStatus] = []
    @State private var isRefreshing = false
    @State private var hasLoaded = false

    var body: some View {
        Form {
            Section("settings.privacy.permissions") {
                if !hasLoaded {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("permission.checking")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(statuses) { status in
                        permissionRow(status)
                            .disabled(app.isStubMode)
                    }
                }
                HStack {
                    Spacer()
                    Button {
                        Task {
                            isRefreshing = true
                            await app.refreshPermissions()
                            isRefreshing = false
                        }
                    } label: {
                        Label("permission.refresh", systemImage: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .disabled(isRefreshing)
                }
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .task(id: app.permissionsRevision) {
            statuses = await app.permissions.statuses
            hasLoaded = true
        }
    }

    @ViewBuilder
    private func permissionRow(_ status: PermissionStatus) -> some View {
        let (symbol, color) = badge(for: status.grant)
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(label(for: status.kind))
                Text(stateLabel(for: status.grant))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            switch status.grant {
            case .undetermined:
                Button("permission.allow") {
                    Task {
                        _ = await app.permissions.request(status.kind)
                        app.permissionsRevision &+= 1
                    }
                }
                .controlSize(.small)
            case .denied, .restricted:
                Button("settings.open_system_settings") {
                    app.permissions.openSystemSettings(for: status.kind)
                }
                .controlSize(.small)
            case .granted:
                EmptyView()
            }
        }
    }

    private func badge(for grant: PermissionGrant) -> (String, Color) {
        switch grant {
        case .granted:      return ("checkmark.circle.fill", .green)
        case .denied:       return ("xmark.octagon.fill",    .red)
        case .restricted:   return ("minus.circle.fill",     .secondary)
        case .undetermined: return ("questionmark.circle.fill", .secondary)
        }
    }

    private func stateLabel(for grant: PermissionGrant) -> LocalizedStringKey {
        switch grant {
        case .granted:      return "permission.granted"
        case .denied:       return "permission.denied"
        case .restricted:   return "permission.restricted"
        case .undetermined: return "permission.not_requested"
        }
    }

    private func label(for kind: PermissionKind) -> LocalizedStringKey {
        switch kind {
        case .microphone:    return "permission.microphone"
        case .systemAudio:   return "permission.system_audio"
        case .screenCapture: return "permission.screen_capture"
        }
    }
}
