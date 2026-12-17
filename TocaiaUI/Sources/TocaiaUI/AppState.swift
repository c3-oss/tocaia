import Foundation
import Observation
import os
import TocaiaCore
#if canImport(AppKit)
import AppKit
#endif

@MainActor
@Observable
public final class AppState {
    public typealias SummaryProvider = @Sendable ([TranscriptSegment], String?) async -> MeetingSummarizer.Summary?

    public var audio: any AudioCaptureService
    public var transcript: any TranscriptService
    public var suggestions: any SuggestionService
    public var meetings: any MeetingStore
    public var suggestionFeedback: any SuggestionFeedbackStore
    public var telemetry: any DebugTelemetryStore
    public var permissions: any PermissionStore
    public var hideAll: any HideAllController
    public var mcpHost: any MCPHostService
    public var screenshotCapture: any ScreenshotCaptureService
    public var credentials: OpenAICredentials
    public var llm: LLMCredentials
    public var llmConfig: LLMConfigStore
    public let configStore: ConfigFileStore

    public var captureState: CaptureState = .idle
    public var activeMeeting: Meeting?
    public var activeSuggestionCard: Suggestion?
    public var hideAllActive: Bool = false

    public var permissionsRevision: Int = 0
    public var openAIConfigured: Bool = false
    public var llmConfigured:    Bool = false
    public let isStubMode: Bool
    public var currentLocale: Locale = .current

    public var lastStartError: String?

    public let storageIsVolatile: Bool
    public var storageDegraded: Bool { storageIsVolatile || !failedWrites.isEmpty }
    public private(set) var resumeFailed = false
    public private(set) var retryingSummaryID: Meeting.ID?
    public var captureDegraded: Bool = false

    private var bootstrapped = false
    private let summaryProvider: SummaryProvider?
    private var cancelSummaries: [Meeting.ID: () -> Void] = [:]
    private var failedWrites: Set<MeetingWrite> = []
    private var recorder: MeetingRecorder?
    private var startTask: Task<Void, Never>?
    private var controlTask: Task<Void, Never>?
    private var disconnectTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    private var changingAudio = false
    private var isShuttingDown = false
    private var needsReconnect = false
    private var keyRevocation = UUID()
    @ObservationIgnored private var observedSpeechKey: String?
    private var startingMeetingID: Meeting.ID?
    private let visionEnabled: @MainActor () -> Bool
    private var activationObserver: NSObjectProtocol?
    private var configObserverTask: Task<Void, Never>?
    private var activeMeetingLanguage: String?

    public var activeOrStartingMeetingID: Meeting.ID? {
        activeMeeting?.id ?? startingMeetingID
    }

    public var hasTranscriptionCredentials: Bool {
        isStubMode || openAIConfigured
    }

    private let log = Logger(subsystem: "app.tocaia.Tocaia", category: "app.state")

    public var activeMeetingTitle: String {
        activeMeeting?.title ?? String(localized: "meeting.untitled")
    }

    public var activeMeetingStartedAt: Date? {
        activeMeeting?.startedAt
    }

    public init() {
        let useStubs = ProcessInfo.processInfo.environment["TOCAIA_USE_STUBS"] == "1"
        self.isStubMode = useStubs
        let store: ConfigFileStore = useStubs ? .inMemory() : .shared
        self.configStore = store
        self.visionEnabled = { !useStubs && UserDefaults.standard.bool(forKey: "tocaia.screen.vision") }
        let credentials = OpenAICredentials(store: store)
        let llm = LLMCredentials(store: store)
        let llmConfig = LLMConfigStore(store: store)
        self.credentials = credentials
        self.llm = llm
        self.llmConfig = llmConfig

        if useStubs {
            self.storageIsVolatile = false
            self.summaryProvider = nil
            self.audio = StubAudioCaptureService()
            self.transcript = StubTranscriptService()
            self.permissions = StubPermissionStore()
            self.telemetry = StubDebugTelemetryStore()
            self.suggestions = StubSuggestionService()
            self.meetings = StubMeetingStore()
            self.suggestionFeedback = StubSuggestionFeedbackStore()
            self.mcpHost = StubMCPHostService()
            self.screenshotCapture = StubScreenshotCaptureService()
        } else {
            let liveAudio = LiveAudioCaptureService()
            self.audio = liveAudio
            let liveTelemetry = LiveDebugTelemetryStore(
                audioService: liveAudio,
                credentials: credentials
            )
            self.telemetry = liveTelemetry
            let liveTranscript = RealtimeTranscriptService(
                credentials: credentials,
                audioService: liveAudio,
                sessionConfig: RealtimeSessionConfig(),
                telemetryHook: { source, event in
                    liveTelemetry.recordSTT(source: source, event: event)
                }
            )
            self.transcript = liveTranscript
            self.permissions = LivePermissionStore(settingsOpener: LiveSystemSettingsOpener())
            let liveMeetings = SwiftDataMeetingStore(modelContainer: PersistenceContainer.shared)
            self.storageIsVolatile = PersistenceContainer.isVolatile
            self.meetings = liveMeetings
            self.suggestionFeedback = liveMeetings
            let liveHost = LiveMCPHostService(telemetry: liveTelemetry, configStore: store)
            self.mcpHost = liveHost
            liveTelemetry.attachMCPHostSummary { [weak liveHost] in
                liveHost?.summary() ?? (ready: 0, total: 0, callsLastMinute: 0)
            }
            self.suggestions = LLMSuggestionService(
                credentials: llm,
                configStore: llmConfig,
                transcript: liveTranscript,
                mcpHost: liveHost,
                feedbackStore: liveMeetings,
                telemetryHook: { message in
                    liveTelemetry.recordLLM(message)
                }
            )
            let summarizer = MeetingSummarizer(credentials: llm, configStore: llmConfig)
            self.summaryProvider = { segments, context in
                await summarizer.summarize(transcript: segments, inputContext: context)
            }
            self.screenshotCapture = LiveScreenshotCaptureService()
        }
        self.hideAll = useStubs ? (StubHideAllController() as any HideAllController) : LiveHideAllController()
        refreshConfiguredFlags()
        refreshLocale()
    }

    public init(
        audio: any AudioCaptureService,
        transcript: any TranscriptService,
        suggestions: any SuggestionService = StubSuggestionService(),
        meetings: any MeetingStore = StubMeetingStore(),
        suggestionFeedback: any SuggestionFeedbackStore = StubSuggestionFeedbackStore(),
        telemetry: any DebugTelemetryStore,
        permissions: any PermissionStore,
        hideAll: any HideAllController = StubHideAllController(),
        mcpHost: any MCPHostService = StubMCPHostService(),
        screenshotCapture: any ScreenshotCaptureService = StubScreenshotCaptureService(),
        configStore: ConfigFileStore = .inMemory(),
        credentials: OpenAICredentials? = nil,
        llm: LLMCredentials? = nil,
        llmConfig: LLMConfigStore? = nil,
        visionEnabled: @escaping @MainActor () -> Bool = { false },
        summaryProvider: SummaryProvider? = nil,
        storageIsVolatile: Bool = false,
        isStubMode: Bool = true
    ) {
        self.isStubMode = isStubMode
        self.storageIsVolatile = storageIsVolatile
        self.summaryProvider = summaryProvider
        self.audio = audio
        self.transcript = transcript
        self.suggestions = suggestions
        self.meetings = meetings
        self.suggestionFeedback = suggestionFeedback
        self.telemetry = telemetry
        self.permissions = permissions
        self.hideAll = hideAll
        self.mcpHost = mcpHost
        self.screenshotCapture = screenshotCapture
        self.configStore = configStore
        self.visionEnabled = visionEnabled
        self.credentials = credentials ?? OpenAICredentials(store: configStore)
        self.llm = llm ?? LLMCredentials(store: configStore)
        self.llmConfig = llmConfig ?? LLMConfigStore(store: configStore)
        refreshConfiguredFlags()
        refreshLocale()
    }

    public func saveOpenAIKey(_ key: String) throws {
        try credentials.setKey(key)
        refreshConfiguredFlags()
    }

    public func removeOpenAIKey() throws {
        try credentials.setKey(nil)
        refreshConfiguredFlags()
    }

    public func saveLLMConfig(_ config: LLMConfig, apiKey: String?) throws {
        try llmConfig.update(config, apiKey: apiKey)
        refreshConfiguredFlags()
    }

    public func removeLLMKey() throws {
        try llmConfig.reset()
        refreshConfiguredFlags()
    }

    private func refreshConfiguredFlags() {
        let speechKey = credentials.currentKey()
        openAIConfigured = credentials.isConfigured
        llmConfigured    = llm.isConfigured
        if speechKey != observedSpeechKey {
            observedSpeechKey = speechKey
            restartTranscription()
        }
    }

    private func mergedMCPConfigs() -> [MCPServerConfig] {
        let defaults = MCPDefaultConfigs.bootSet()
        let custom   = configStore.current.mcp.customServers
        return defaults + custom
    }

    public enum MCPServerOrigin: Sendable { case `default`, custom }

    public func mcpServerOrigin(_ name: String) -> MCPServerOrigin {
        let defaults = MCPDefaultConfigs.bootSet().map(\.name)
        return defaults.contains(name) ? .default : .custom
    }

    public func mcpServerAllowedTools(_ name: String) -> Set<String>? {
        mergedMCPConfigs().first { $0.name == name }?.allowedTools
    }

    public func mcpServerTransportKind(_ name: String) -> MCPTransportKind? {
        mergedMCPConfigs().first { $0.name == name }?.transportKind
    }

    public func mcpServerHTTPAuthSummary(_ name: String) -> MCPAuthSummary? {
        mergedMCPConfigs().first { $0.name == name }?.httpAuthSummary
    }

    public func rebootMCP() async {
        guard !isStubMode, !isShuttingDown else { return }
        await mcpHost.boot(configs: mergedMCPConfigs())
    }

    public func authorizeMCPServer(_ name: String) async throws {
        guard !isStubMode, !isShuttingDown, let opener = AppState.oauthURLOpener else {
            throw MCPAuthorizer.Failure.oauth("no_url_opener_on_this_platform")
        }
        try await MCPAuthorizer.runAuthorizationFlow(for: name, openURL: opener, store: configStore)
        await rebootMCP()
    }

    private static let oauthURLOpener: (@Sendable (URL) -> Void)? = {
        #if canImport(AppKit)
        return { url in
            Task { @MainActor in
                NSWorkspace.shared.open(url)
            }
        }
        #else
        return nil
        #endif
    }()

    public func renameMeeting(id: Meeting.ID, to title: String) async throws {
        try await meetings.renameMeeting(id: id, to: title)
    }

    public func deleteMeeting(id: Meeting.ID) async throws {
        guard id != activeOrStartingMeetingID, id != retryingSummaryID else { throw MeetingStoreError.activeMeeting }
        try await meetings.deleteMeeting(id: id)
    }

    public func markSuggestionUseful(_ suggestion: Suggestion) {
        guard activeMeeting != nil, captureState == .listening else { return }
        recorder?.recordAcceptance(suggestion, in: suggestionFeedback)
    }

    public func saveLanguage(_ language: String?) throws {
        let normalized = language?.trimmingCharacters(in: .whitespacesAndNewlines)
        try configStore.update { config in
            config.ui.language = (normalized?.isEmpty ?? true) ? nil : normalized
        }
        refreshLocale()
    }

    private func refreshLocale() {
        let raw = configStore.current.ui.language
        if let raw, !raw.isEmpty {
            currentLocale = Locale(identifier: raw)
        } else {
            currentLocale = .current
        }
    }

    private func startConfigObserver() {
        configObserverTask?.cancel()
        let stream = configStore.stream()
        configObserverTask = Task { @MainActor [weak self] in
            for await _ in stream {
                self?.refreshLocale()
                self?.refreshConfiguredFlags()
            }
        }
    }

    public func bootstrap() {
        guard !bootstrapped else { return }
        bootstrapped = true

        startConfigObserver()

        if !isStubMode {
            Task {
                await rebootMCP()
                if !isShuttingDown, ProcessInfo.processInfo.environment["TOCAIA_MCP_PROBE"] == "1" {
                    await MCPDefaultConfigs.runProbe(host: mcpHost)
                }
            }
        }

        #if canImport(AppKit)
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                await self.refreshPermissions()
            }
        }
        #endif
    }

    public func refreshPermissions() async {
        if let live = permissions as? LivePermissionStore {
            await live.refresh()
        }
        permissionsRevision &+= 1
    }

    public func startMeeting(
        title: String,
        language: String? = nil,
        inputContext: String? = nil
    ) async {
        guard activeMeeting == nil, startTask == nil, stopTask == nil, !isShuttingDown else { return }
        let start = Task {
            defer {
                startingMeetingID = nil
                startTask = nil
            }
            await beginMeeting(title: title, language: language, inputContext: inputContext)
        }
        startTask = start
        await start.value
    }

    private func canStartMeeting() -> Bool {
        guard stopTask == nil else { return false }
        refreshConfiguredFlags()
        guard hasTranscriptionCredentials, !Task.isCancelled else {
            lastStartError = String(localized: "meeting.idle.requires_openai")
            return false
        }
        return true
    }

    private func beginMeeting(title: String, language: String?, inputContext: String?) async {
        guard canStartMeeting() else { return }
        let meeting: Meeting
        do {
            meeting = try await meetings.startMeeting(title: title, inputContext: inputContext)
        } catch {
            guard canStartMeeting() else { return }
            recordWrite(.session, succeeded: false)
            lastStartError = String(localized: "meeting.start_failed")
            return
        }
        startingMeetingID = meeting.id
        guard canStartMeeting() else {
            await rollbackStart(meeting.id)
            return
        }

        do {
            try await audio.start()
        } catch {
            updateAudioHealth()
            await rollbackStart(meeting.id)
            if canStartMeeting() { lastStartError = String(localized: "meeting.start_failed") }
            return
        }
        guard canStartMeeting() else {
            await audio.stop()
            await rollbackStart(meeting.id)
            return
        }

        updateAudioHealth()
        failedWrites.removeAll()
        resumeFailed = false
        lastStartError = nil
        activeMeetingLanguage = language
        let recorder = MeetingRecorder(
            meetingID: meeting.id,
            store: meetings,
            transcript: transcript,
            capture: screenshotCapture,
            visionEnabled: visionEnabled,
            onVisionEvent: { [telemetry] message in
                (telemetry as? LiveDebugTelemetryStore)?.recordLLM(message)
            },
            onWrite: { [weak self] kind, succeeded in self?.recordWrite(kind, succeeded: succeeded) }
        )
        self.recorder = recorder
        beginTranscription(for: meeting.id)
        suggestions.start(initialContext: meeting.inputContext) { [weak recorder] links in
            await recorder?.recordMeetingLinks(links)
        }
        activeMeeting = meeting
        captureState = .listening
    }

    private func rollbackStart(_ id: Meeting.ID) async {
        do {
            try await meetings.deleteMeeting(id: id)
        } catch {
            recordWrite(.session, succeeded: false)
        }
    }

    private func updateAudioHealth() {
        guard let service = audio as? LiveAudioCaptureService else { return }
        let errors = service.lastStartupErrors
        captureDegraded = !errors.isEmpty
        (telemetry as? LiveDebugTelemetryStore)?.recordAudioStartupErrors(errors)
    }

    private func changeAudio<T>(_ operation: @MainActor () async -> T) async -> T {
        changingAudio = true
        defer {
            changingAudio = false
            updateAudioHealth()
        }
        return await operation()
    }

    private func recordWrite(_ kind: MeetingWrite, succeeded: Bool) {
        if succeeded {
            if failedWrites.contains(kind) { failedWrites.remove(kind) }
        } else if failedWrites.insert(kind).inserted {
            log.error("Meeting data could not be persisted")
        }
    }

    // Stop invalidates queued controls and joins any in-flight device operation.
    private func enqueueControl(_ operation: @escaping @MainActor (Meeting.ID) async -> Void) {
        guard let id = activeMeeting?.id, stopTask == nil, !isShuttingDown else { return }
        let previous = controlTask
        controlTask = Task {
            await previous?.value
            guard activeMeeting?.id == id, stopTask == nil else { return }
            await operation(id)
        }
    }

    public func togglePause() {
        refreshConfiguredFlags()
        guard hasTranscriptionCredentials else { return }
        let revocation = keyRevocation
        enqueueControl { [self] id in
            guard revocation == keyRevocation else { return }
            switch captureState {
            case .listening:
                await pauseCapture()
            case .paused:
                await resumeCapture(for: id, revocation: revocation)
            default:
                break
            }
        }
    }

    private func pauseCapture() async {
        recorder?.suspend()
        await transcript.suspend()
        await suggestions.suspend()
        guard stopTask == nil else { return }
        await changeAudio { await audio.pause() }
        guard stopTask == nil else { return }
        captureState = .paused
        SuggestionPanelController.shared?.hide(state: self)
    }

    private func resumeCapture(for meetingID: Meeting.ID, revocation: UUID) async {
        await disconnectTask?.value
        guard stopTask == nil, keyRevocation == revocation, hasTranscriptionCredentials else { return }
        let resumed = await changeAudio { await audio.resume() }
        guard stopTask == nil else { return }
        resumeFailed = !resumed
        guard resumed else { return }
        refreshConfiguredFlags()
        if keyRevocation == revocation {
            if needsReconnect { beginTranscription(for: meetingID) }
            await transcript.resume()
        }
        if stopTask == nil, keyRevocation == revocation { await suggestions.resume() }
        guard stopTask == nil else { return }
        guard keyRevocation == revocation else {
            await pauseCapture()
            return
        }
        recorder?.resume()
        captureState = .listening
    }

    private func beginTranscription(for meetingID: Meeting.ID) {
        needsReconnect = false
        (telemetry as? LiveDebugTelemetryStore)?.beginSTTSession(language: activeMeetingLanguage)
        transcript.start(meetingID: meetingID, language: activeMeetingLanguage)
    }

    public func restartTranscription() {
        let revoked = !hasTranscriptionCredentials
        if revoked {
            resumeFailed = false
            keyRevocation = UUID()
            startTask?.cancel()
            recorder?.suspend()
        }
        enqueueControl { [self] id in
            if revoked, captureState == .listening { await pauseCapture() }
            guard stopTask == nil, disconnectTask == nil else { return }
            if needsReconnect {
                reconnectIfListening(for: id)
                return
            }
            needsReconnect = true
            // Device controls stay available while the old socket drains.
            disconnectTask = Task {
                await transcript.disconnect()
                disconnectTask = nil
                enqueueControl { [self] id in reconnectIfListening(for: id) }
            }
        }
    }

    private func reconnectIfListening(for id: Meeting.ID) {
        guard needsReconnect, disconnectTask == nil, openAIConfigured, captureState == .listening else { return }
        beginTranscription(for: id)
    }

    public func stopMeeting() async {
        if let stopTask {
            await stopTask.value
            return
        }
        guard activeMeeting != nil || startTask != nil else { return }
        startTask?.cancel()
        recorder?.suspend()
        let wantsSummary = summaryProvider != nil && llm.isConfigured
        let stop = Task {
            defer { stopTask = nil }
            await startTask?.value
            if changingAudio { await controlTask?.value }
            if let meeting = activeMeeting {
                await finishMeeting(meeting, wantsSummary: wantsSummary)
            }
        }
        stopTask = stop
        await stop.value
    }

    private func finishMeeting(_ meeting: Meeting, wantsSummary: Bool) async {
        await audio.stop()
        let stoppedAt = Date()
        updateAudioHealth()
        captureState = .processing
        resumeFailed = false
        SuggestionPanelController.shared?.hide(state: self)
        await controlTask?.value
        controlTask = nil
        await suggestions.stop()

        func persistCaptureEnd() async {
            do {
                try await meetings.markCaptureEnded(meetingID: meeting.id, at: stoppedAt, summaryPending: wantsSummary)
                recordWrite(.session, succeeded: true)
            } catch {
                recordWrite(.session, succeeded: false)
            }
        }
        await persistCaptureEnd()
        await disconnectTask?.value
        await transcript.stop()
        await recorder?.finish(endsWithTranscript: transcript.finishesStreamOnStop)
        recorder = nil

        if failedWrites.contains(.session) { await persistCaptureEnd() }
        if wantsSummary { _ = await saveSummary(for: meeting, segments: transcript.backlog) }

        await suggestionFeedback.consolidateAcceptedFeedback(maxRetained: 200)
        activeMeetingLanguage = nil
        needsReconnect = false
        captureDegraded = false
        activeMeeting = nil
        captureState = .idle
    }

    public func shutdown() async {
        isShuttingDown = true
        for cancel in cancelSummaries.values { cancel() }
        await stopMeeting()
        await mcpHost.shutdown()
        configObserverTask?.cancel()
        configObserverTask = nil
        #if canImport(AppKit)
        if let observer = activationObserver {
            NotificationCenter.default.removeObserver(observer)
            activationObserver = nil
        }
        #endif
    }
}

extension AppState {
    @discardableResult
    public func retrySummary(for id: Meeting.ID) async -> Bool {
        guard !isShuttingDown, retryingSummaryID == nil, activeOrStartingMeetingID != id,
              summaryProvider != nil, llm.isConfigured else { return false }
        retryingSummaryID = id
        defer { retryingSummaryID = nil }
        guard let detail = await meetings.detail(for: id), detail.meeting.summaryPending,
              !isShuttingDown, !Task.isCancelled else { return false }
        return await saveSummary(for: detail.meeting, segments: detail.transcript)
    }

    private func saveSummary(for meeting: Meeting, segments: [TranscriptSegment]) async -> Bool {
        let finals = segments.filter(\.hasFinalText)
        if meeting.summaryPending && finals.isEmpty { return false }
        let summary: MeetingSummarizer.Summary?
        if finals.isEmpty {
            summary = .init(contextBrief: nil, decisions: [], actionItems: [])
        } else {
            summary = await requestSummary(for: meeting, segments: finals)
        }
        guard !Task.isCancelled, !(isShuttingDown && meeting.summaryPending) else { return false }
        do {
            if let summary, summary.isComplete {
                try await meetings.finalize(
                    meetingID: meeting.id,
                    decisions: summary.decisions,
                    actionItems: summary.actionItems,
                    contextBrief: summary.contextBrief
                )
            } else {
                try await meetings.savePartialSummary(meetingID: meeting.id, contextBrief: summary?.contextBrief)
            }
            recordWrite(.summary, succeeded: true)
            return summary?.isComplete == true
        } catch {
            recordWrite(.summary, succeeded: false)
            return false
        }
    }

    private func requestSummary(for meeting: Meeting, segments: [TranscriptSegment]) async -> MeetingSummarizer.Summary? {
        guard let summaryProvider, llm.isConfigured, !isShuttingDown, !Task.isCancelled else { return nil }
        // Finishing the stream lets Quit proceed even when a provider ignores cancellation.
        let (results, continuation) = AsyncStream<MeetingSummarizer.Summary>.makeStream()
        let request = Task {
            if !Task.isCancelled, let summary = await summaryProvider(segments, meeting.inputContext) {
                continuation.yield(summary)
            }
            continuation.finish()
        }
        cancelSummaries[meeting.id] = {
            request.cancel()
            continuation.finish()
        }
        defer {
            request.cancel()
            cancelSummaries[meeting.id] = nil
        }
        var iterator = results.makeAsyncIterator()
        let result = await iterator.next()
        return isShuttingDown || Task.isCancelled ? nil : result
    }
}

@MainActor
public final class AppStateBridge {
    public static let shared = AppStateBridge()
    public var state: AppState?
    private init() {}
}
