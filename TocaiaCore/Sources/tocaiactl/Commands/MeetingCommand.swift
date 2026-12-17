import ArgumentParser
import Foundation
import TocaiaCore

struct MeetingCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "meeting",
        abstract: "Drive the same meeting/audio/STT/suggestion pipeline as the GUI from the terminal.",
        subcommands: [Run.self]
    )
}

private final class CoordinatorBox: @unchecked Sendable {
    weak var coordinator: MeetingCoordinator?
}

enum MeetingOutputFormat: String, ExpressibleByArgument, CaseIterable {
    case jsonl
    case text
}

extension MeetingCommand {
    struct Run: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "run",
            abstract: "Start a meeting against real OpenAI Realtime STT + LLM. Audio source defaults to the microphone; pass --audio-source file:<path> to feed a fixture WAV instead."
        )

        @OptionGroup var chat: ChatOptions

        @Option(name: .long, help: "Read a settings snapshot and skip MCP servers that require OAuth token writes.")
        var configFile: String?

        @Option(name: .long, help: "Environment variable holding this model's chat key.")
        var apiKeyEnv: String?

        @Option(name: .long, help: "Audio source. 'mic' (default) uses the live microphone + system audio. 'file:<path>' feeds a WAV through the same STT/LLM pipeline.")
        var audioSource: String = "mic"

        @Option(name: .long, help: "File-source playback speedup (1.0 = real time, max 4.0).")
        var speedup: Double = 1.0

        @Option(name: .long, help: "Grace seconds after file audio EOF before stopping the coordinator (covers late STT finals plus the suggestion debounce and a tool-using LLM flush).")
        var liveGraceSeconds: Double = 60

        @Option(name: .long, help: "Output format. jsonl is one event per line; text is human-readable.")
        var output: MeetingOutputFormat = .jsonl

        @Option(name: .long, help: "Optional path to write events to as JSONL (in addition to stdout).")
        var eventsLog: String?

        @Option(name: .long, help: "Maximum runtime in seconds (mic source only). 0 = unbounded.")
        var maxRuntime: Double = 0

        @Option(name: .long, help: "Initial meeting context passed to LLMSuggestionService.")
        var inputContext: String?

        @Option(name: .long, help: "Override transcript language; e.g. pt-BR or en-US.")
        var language: String?

        @Option(name: .long, help: "Meeting title. Defaults to 'tocaiactl-meeting'.")
        var title: String = "tocaiactl-meeting"

        func validate() throws {
            guard speedup.isFinite, speedup > 0,
                  (0..<Double(Int64.max)).contains(liveGraceSeconds),
                  (0..<Double(Int64.max)).contains(maxRuntime) else {
                throw ValidationError("Use a positive speedup and finite, nonnegative durations.")
            }
        }

        func run() async throws {
            try await CLI.withTerminationHandler { try await runMeeting() }
        }

        private func runMeeting() async throws {
            try Task.checkCancellation()
            let referenceDate = Date()
            let settings = try loadSettings()
            let saved = settings.current
            let credentials = try MeetingCredentials(saved: saved, options: chat, keyEnv: apiKeyEnv)
            let (audio, fileSource) = try buildAudioSource()
            let eventsLogHandle = try openEventsLog(audioPath: fileSource?.urlPath)
            defer { try? eventsLogHandle?.close() }
            CLI.stderr("meeting run title=\(title) language=\(language ?? "auto") audio=\(describeSource(fileSource: fileSource))")

            let transcript = RealtimeTranscriptService(
                credentials: credentials.speech,
                audioService: audio,
                sessionConfig: RealtimeSessionConfig()
            )
            let coordinatorBox = CoordinatorBox()
            let llmTelemetry: LLMSuggestionService.TelemetryHook = { message in
                coordinatorBox.coordinator?.emitTelemetry(source: "llm", message: message)
            }

            let mcpConfigs = MCPDefaultConfigs.bootSet() + saved.mcp.customServers
            let mcpHost: LiveMCPHostService?
            if mcpConfigs.isEmpty {
                CLI.stderr("meeting run mcp=disabled (no servers configured)")
                mcpHost = nil
            } else {
                let names = mcpConfigs.map(\.name).joined(separator: ",")
                CLI.stderr("meeting run mcp.boot servers=\(names)")
                do {
                    mcpHost = try await MCPHostBootstrap.boot(
                        configs: mcpConfigs,
                        telemetry: StderrMCPTelemetry(),
                        configStore: settings
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    CLI.stderr("meeting run mcp.boot_failed=\(error). Continuing without MCP.")
                    mcpHost = nil
                }
            }

            let envTemperature = ProcessInfo.processInfo.environment["TOCAIA_LLM_TEMPERATURE"]
                .flatMap(Double.init)
            let envMaxTokens = ProcessInfo.processInfo.environment["TOCAIA_LLM_MAX_TOKENS"]
                .flatMap(Int.init)
            let envReasoningEffort = ProcessInfo.processInfo.environment["TOCAIA_LLM_REASONING_EFFORT"]
            let suggestions = LLMSuggestionService(
                credentials: credentials.chat,
                configStore: credentials.config,
                transcript: transcript,
                mcpHost: mcpHost,
                maxTokens: envMaxTokens ?? 2000,
                temperature: envTemperature ?? 0.2,
                reasoningEffort: envReasoningEffort ?? "low",
                telemetryHook: llmTelemetry
            )
            let coordinator = MeetingCoordinator(
                components: .init(
                    audio: audio,
                    transcript: transcript,
                    suggestions: suggestions,
                    language: language,
                    inputContext: inputContext
                ),
                referenceDate: referenceDate
            )
            coordinatorBox.coordinator = coordinator

            let eventStream = coordinator.events()
            let printer = Task { [eventsLogHandle, format = output] in
                for await event in eventStream {
                    try emit(event, format: format, log: eventsLogHandle)
                }
            }

            let started = await withTaskCancellationHandler {
                let completion = fileSource?.awaitCompletion()
                if !Task.isCancelled { await coordinator.start() }
                let started = await coordinator.currentState == .listening
                if started {
                    if let completion {
                        for await _ in completion {
                            await coordinator.notifyAudioEOF(detail: "file_source_complete")
                            try? await Task.sleep(for: .seconds(liveGraceSeconds))
                            break
                        }
                    } else {
                        await waitForShutdown()
                    }
                }
                await coordinator.stop()
                return started
            } onCancel: {
                Task { await mcpHost?.shutdown() }
            }
            await mcpHost?.shutdown()
            try await printer.value
            try Task.checkCancellation()
            if !started { throw ExitCode.failure }
        }

        func loadSettings() throws -> ConfigFileStore {
            guard let configFile else { return .shared }
            let bytes = try Data(contentsOf: URL(fileURLWithPath: configFile))
            var snapshot = try JSONDecoder().decode(ConfigFileStore.Config.self, from: bytes)
            let count = snapshot.mcp.customServers.count
            snapshot.mcp.customServers.removeAll { server in
                guard case .http(let http) = server.transport, case .oauth = http.auth else { return false }
                return true
            }
            let skipped = count - snapshot.mcp.customServers.count
            if skipped > 0 {
                CLI.stderr("WARNING: Skipped \(skipped) OAuth MCP server(s). A read-only --config-file cannot persist refreshed tokens.")
            }
            return .inMemory(snapshot)
        }

        private func buildAudioSource() throws -> (any AudioCaptureService, FileAudioCaptureService?) {
            if audioSource == "mic" {
                return (LiveAudioCaptureService(), nil)
            }
            if audioSource.hasPrefix("file:") {
                let path = String(audioSource.dropFirst("file:".count))
                guard !path.isEmpty else {
                    throw ValidationError("--audio-source file:<path> requires a path")
                }
                let url = URL(fileURLWithPath: path)
                guard FileManager.default.fileExists(atPath: url.path) else {
                    throw ValidationError("audio file not found: \(url.path)")
                }
                let source = try FileAudioCaptureService(wavURL: url, speedup: speedup)
                return (source, source)
            }
            throw ValidationError("unknown --audio-source: \(audioSource). Use 'mic' or 'file:<path>'.")
        }

        private func describeSource(fileSource: FileAudioCaptureService?) -> String {
            if let fileSource {
                return "file path=\(fileSource.urlPath) speedup=\(speedup) duration=\(String(format: "%.2fs", fileSource.totalDurationSeconds))"
            }
            return "mic"
        }

        func openEventsLog(audioPath: String?) throws -> FileHandle? {
            guard let eventsLog else { return nil }
            let url = URL(fileURLWithPath: eventsLog)
            try FixtureGenerator.checkOutputs([url], sourceURL: ConfigFileStore.defaultURL())
            for path in [configFile, audioPath].compactMap({ $0 }) {
                try FixtureGenerator.checkOutputs([url], sourceURL: URL(fileURLWithPath: path))
            }
            try Data().write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            return try FileHandle(forWritingTo: url)
        }

        private func waitForShutdown() async {
            if maxRuntime > 0 {
                try? await Task.sleep(for: .seconds(maxRuntime))
                return
            }
            try? await Task.sleep(nanoseconds: UInt64.max)
        }

        private func emit(_ event: MeetingEvent, format: MeetingOutputFormat, log: FileHandle?) throws {
            let line = format == .jsonl ? event.jsonl : renderText(event)
            let data = Data((line + "\n").utf8)
            try FileHandle.standardOutput.write(contentsOf: data)
            if let log {
                try log.write(contentsOf: format == .jsonl ? data : Data((event.jsonl + "\n").utf8))
            }
        }

        private func renderText(_ event: MeetingEvent) -> String {
            switch event {
            case .lifecycle(let payload):
                return String(format: "%6.2fs  lifecycle=%@%@", payload.elapsedSeconds, payload.kind, payload.detail.map { " (\($0))" } ?? "")
            case .transcript(let payload):
                return String(format: "%6.2fs  %@ %@: %@", payload.elapsedSeconds, payload.isFinal ? "[final]" : "[partial]", payload.speaker, payload.text)
            case .suggestion(let payload):
                let reason = payload.reason.map { " [\($0)]" } ?? ""
                return String(format: "%6.2fs  SUGGESTION: %@%@\n        %@", payload.elapsedSeconds, payload.title, reason, payload.body)
            case .error(let payload):
                return String(format: "%6.2fs  ERROR phase=%@ %@", payload.elapsedSeconds, payload.phase, payload.message)
            }
        }
    }
}
