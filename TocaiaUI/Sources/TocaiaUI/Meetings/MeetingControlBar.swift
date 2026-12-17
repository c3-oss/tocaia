import SwiftUI
import TocaiaCore

public struct MeetingControlBar: View {
    @Environment(AppState.self) private var app
    @Environment(\.openSettings) private var openSettings
    @State private var showStartSheet = false
    @State private var draftTitle: String = ""
    @State private var draftLanguage: String? = nil
    @State private var draftContext: String = ""
    @State private var isStopping = false

    public init() {}

    public var body: some View {
        Group {
            if app.activeMeeting != nil {
                activeBar
            } else {
                idleBar
            }
        }
        .sheet(isPresented: $showStartSheet) {
            startSheet
        }
    }

    @ViewBuilder
    private var idleBar: some View {
        let openAIReady = app.hasTranscriptionCredentials
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "mic.slash.fill")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text("meeting.idle.title")
                    .font(.headline)
                Text(openAIReady ? "meeting.idle.body" : "meeting.idle.requires_openai")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 12)
            Button {
                draftTitle = defaultTitle()
                draftContext = ""
                showStartSheet = true
            } label: {
                Label("meeting.start", systemImage: "mic.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .disabled(!openAIReady)
        }
        .padding(18)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private var activeBar: some View {
        HStack(spacing: 12) {
            StatusBanner(
                state: app.captureState,
                meetingTitle: app.activeMeetingTitle,
                meetingStartedAt: app.activeMeetingStartedAt ?? .now,
                layout: .full,
                onAddKey: app.hasTranscriptionCredentials ? nil : { openSettings() },
                onToggle: { app.togglePause() }
            )
            Button {
                isStopping = true
                Task {
                    await app.stopMeeting()
                    isStopping = false
                }
            } label: {
                if isStopping {
                    ProgressView().controlSize(.small)
                } else {
                    Label("meeting.stop", systemImage: "stop.fill")
                }
            }
            .buttonStyle(.bordered)
            .tint(.red)
            .controlSize(.small)
            .disabled(isStopping || app.captureState == .processing)
        }
    }

    @ViewBuilder
    private var startSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("meeting.title.sheet.title")
                .font(.title3).fontWeight(.semibold)
            Text("meeting.title.sheet.body")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField("meeting.title.label", text: $draftTitle, prompt: Text("meeting.title.placeholder"))
                .textFieldStyle(.roundedBorder)
                .onSubmit { confirmStart() }
            Picker("meeting.language", selection: $draftLanguage) {
                Text("meeting.language.auto").tag(String?.none)
                Text("meeting.language.en").tag(String?.some("en"))
                Text("meeting.language.pt_br").tag(String?.some("pt-BR"))
                Text("meeting.language.es").tag(String?.some("es"))
                Text("meeting.language.de").tag(String?.some("de"))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("meeting.context").font(.callout)
                TextEditor(text: $draftContext)
                    .frame(height: 80)
                    .font(.body)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                    )
                Text("meeting.context.hint")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("meeting.title.sheet.cancel") { showStartSheet = false }
                    .keyboardShortcut(.escape, modifiers: [])
                Button("meeting.start") { confirmStart() }
                    .keyboardShortcut(.return, modifiers: [])
                    .buttonStyle(.borderedProminent)
                    .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func confirmStart() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let language = draftLanguage
        let context = draftContext
        draftContext = ""
        showStartSheet = false
        Task {
            await app.startMeeting(title: trimmed, language: language, inputContext: context)
        }
    }

    private func defaultTitle() -> String {
        let timePart = Date.now.formatted(.dateTime.hour().minute())
        return String(localized: "meeting.untitled") + " · " + timePart
    }
}
