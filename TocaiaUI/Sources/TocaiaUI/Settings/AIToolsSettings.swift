import SwiftUI
import TocaiaCore

struct AIToolsSettings: View {
    @Environment(AppState.self) private var app

    @State private var openAIDraft = ""
    @State private var openAIStatus: Status?

    @State private var savedLLM = LLMConfig.default
    @State private var llmProvider: LLMProviderID = .openai
    @State private var llmBaseURLDraft = ""
    @State private var llmModelDraft = ""
    @State private var llmKeyDraft = ""
    @State private var llmStatus: Status?
    @State private var testing: Target?

    private enum Target { case transcription, chat }

    @MainActor
    private struct Status {
        let message: LocalizedStringKey
        let color: Color

        static let saved = Status(message: "settings.ai.saved", color: .green)
        static let removed = Status(message: "settings.ai.removed", color: .orange)

        static func result(_ outcome: ProviderConnectionProbe.Outcome) -> Status {
            switch outcome {
            case .ready: return Status(message: "settings.ai.test.ok", color: .green)
            case .failed: return Status(message: "settings.ai.test.failed", color: .red)
            case .disconnected: return Status(message: "settings.ai.test.disconnected", color: .red)
            case .timedOut: return Status(message: "settings.ai.test.timeout", color: .orange)
            }
        }

        static func saveError(_ error: Error) -> Status {
            if let error = error as? LLMConfigStore.UpdateError {
                switch error {
                case .invalidBaseURL: return Status(message: "settings.ai.llm.invalid_base_url", color: .red)
                case .keyRequired: return Status(message: "settings.ai.llm.new_origin_key", color: .red)
                }
            }
            let message = String(format: String(localized: "settings.config.error.save_failed"), error.localizedDescription)
            return Status(message: LocalizedStringKey(message), color: .red)
        }
    }

    var body: some View {
        Form {
            openAISection
            llmSection

            Section {
                Text("settings.ai.disclosure")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("settings.ai.llm.disclosure")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .disabled(testing != nil)
        .onAppear { syncLLMDraftsFromStore() }
        .onDisappear { testing = nil }
        .task(id: testing) {
            guard let target = testing, !app.isStubMode else { return }
            let outcome: ProviderConnectionProbe.Outcome
            switch target {
            case .transcription:
                outcome = await ProviderConnectionProbe.transcription(credentials: app.credentials)
            case .chat:
                outcome = await ProviderConnectionProbe.chat(config: savedLLM, credentials: app.llm)
            }
            guard !Task.isCancelled else { return }
            switch target {
            case .transcription: openAIStatus = .result(outcome)
            case .chat: llmStatus = .result(outcome)
            }
            testing = nil
        }
    }

    private var openAISection: some View {
        Section("settings.ai.openai") {
            VStack(alignment: .leading, spacing: 8) {
                SecureField(
                    "",
                    text: $openAIDraft,
                    prompt: Text("settings.ai.openai_key.placeholder")
                )
                .textFieldStyle(.roundedBorder)
                .onChange(of: openAIDraft) { _, value in
                    if !value.isEmpty { openAIStatus = nil }
                }

                actions(
                    for: .transcription,
                    configured: app.openAIConfigured,
                    canSave: !openAIDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    hasEdits: !openAIDraft.isEmpty,
                    status: openAIStatus,
                    save: { updateOpenAI(remove: false) },
                    remove: { updateOpenAI(remove: true) }
                )
            }
        }
    }

    private var llmSection: some View {
        Section("settings.ai.llm") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("settings.ai.llm.provider", selection: $llmProvider) {
                    ForEach(LLMProviderID.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                .onChange(of: llmProvider) { refreshProviderDraft() }

                LabeledContent("settings.ai.llm.base_url") {
                    TextField(
                        "",
                        text: $llmBaseURLDraft,
                        prompt: Text("settings.ai.llm.base_url.placeholder")
                    )
                    .textFieldStyle(.roundedBorder)
                    .disabled(llmProvider != .custom)
                    .onChange(of: llmBaseURLDraft) { _, value in
                        llmKeyDraft = ""
                        if value != savedLLM.baseURL.absoluteString { llmStatus = nil }
                    }
                }

                LabeledContent("settings.ai.llm.model") {
                    TextField(
                        "",
                        text: $llmModelDraft,
                        prompt: Text("settings.ai.llm.model.placeholder")
                    )
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: llmModelDraft) { _, value in
                        if value != savedLLM.model { llmStatus = nil }
                    }
                }

                SecureField(
                    "",
                    text: $llmKeyDraft,
                    prompt: Text("settings.ai.llm.key.placeholder")
                )
                .textFieldStyle(.roundedBorder)
                .onChange(of: llmKeyDraft) { _, value in
                    if !value.isEmpty { llmStatus = nil }
                }

                let hasEdits = draft != savedLLM || !llmKeyDraft.isEmpty
                actions(
                    for: .chat,
                    configured: app.llmConfigured,
                    canSave: draft != nil && hasEdits && (!requiresKey || !trimmedKey.isEmpty),
                    hasEdits: hasEdits,
                    status: llmStatus,
                    save: { updateLLM(remove: false) },
                    remove: { updateLLM(remove: true) }
                )
            }
        }
    }

    private var trimmedKey: String { llmKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var draft: LLMConfig? {
        let model = llmModelDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = llmBaseURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty, let url = URL(string: base), LLMCredentials.isValidBaseURL(url) else { return nil }
        return LLMConfig(providerID: llmProvider, baseURL: url, model: model)
    }

    private var requiresKey: Bool {
        guard let draft, app.llmConfigured else { return true }
        return !LLMCredentials.sameOrigin(savedLLM.baseURL, draft.baseURL)
    }

    @ViewBuilder
    private func actions(
        for target: Target,
        configured: Bool,
        canSave: Bool,
        hasEdits: Bool,
        status: Status?,
        save: @escaping () -> Void,
        remove: @escaping () -> Void
    ) -> some View {
        HStack {
            Circle()
                .fill(configured ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 8, height: 8)
            let label: LocalizedStringKey = configured ? "settings.ai.configured" : "settings.ai.not_configured"
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        HStack(spacing: 8) {
            Button("settings.ai.save", action: save)
                .keyboardShortcut(target == .transcription ? KeyboardShortcut(.return, modifiers: .command) : nil)
                .disabled(!canSave)

            Button("settings.ai.test") { testing = target }
                .disabled(app.isStubMode || !configured || hasEdits)

            if configured {
                Button("settings.ai.remove", role: .destructive, action: remove)
            }
            Spacer()
            if testing == target {
                ProgressView().controlSize(.small)
            }
        }
        if testing != target {
            if let status {
                Text(status.message).font(.caption).foregroundStyle(status.color)
            } else if target == .chat && draft == nil && !llmBaseURLDraft.isEmpty && !llmModelDraft.isEmpty {
                Text("settings.ai.llm.invalid_base_url").font(.caption).foregroundStyle(.red)
            } else if target == .chat && draft != nil && requiresKey && trimmedKey.isEmpty && configured {
                Text("settings.ai.llm.new_origin_key").font(.caption).foregroundStyle(.orange)
            } else if hasEdits && configured {
                Text("settings.ai.test.save_first").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func updateOpenAI(remove: Bool) {
        do {
            if remove {
                try app.removeOpenAIKey()
            } else {
                try app.saveOpenAIKey(openAIDraft)
            }
            openAIDraft = ""
            openAIStatus = remove ? .removed : .saved
        } catch {
            openAIStatus = .saveError(error)
        }
    }

    private func syncLLMDraftsFromStore() {
        savedLLM = app.llmConfig.current
        llmProvider = savedLLM.providerID
        llmBaseURLDraft = savedLLM.baseURL.absoluteString
        llmModelDraft = savedLLM.model
        llmKeyDraft = ""
    }

    private func refreshProviderDraft() {
        if llmProvider == savedLLM.providerID {
            syncLLMDraftsFromStore()
        } else {
            llmBaseURLDraft = llmProvider.defaultBaseURL?.absoluteString ?? ""
            llmModelDraft = llmProvider.defaultModel
            llmKeyDraft = ""
        }
        llmStatus = nil
    }

    private func updateLLM(remove: Bool) {
        do {
            if remove {
                try app.removeLLMKey()
            } else if let draft {
                try app.saveLLMConfig(draft, apiKey: trimmedKey)
            } else {
                llmStatus = Status(message: "settings.ai.llm.invalid_base_url", color: .red)
                return
            }
            syncLLMDraftsFromStore()
            llmStatus = remove ? .removed : .saved
        } catch {
            llmStatus = .saveError(error)
        }
    }
}
