import Foundation
import os

public struct ScenarioRunner: Sendable {
    public struct Options: Sendable {
        public let ttsProvider: TTSProvider
        public let openAICredentials: OpenAICredentials
        public let llmCredentials: LLMCredentials
        public let llmConfigStore: LLMConfigStore
        public let cache: AudioFixtureCache?
        public let fileSpeedup: Double
        public let liveGraceSeconds: TimeInterval
        public let language: String?
        public let inputContext: String?
        public let now: @Sendable () -> Date

        public init(
            ttsProvider: TTSProvider,
            openAICredentials: OpenAICredentials,
            llmCredentials: LLMCredentials,
            llmConfigStore: LLMConfigStore,
            cache: AudioFixtureCache? = nil,
            fileSpeedup: Double = 1.0,
            liveGraceSeconds: TimeInterval = 60,
            language: String? = nil,
            inputContext: String? = nil,
            now: @Sendable @escaping () -> Date = { Date() }
        ) {
            self.ttsProvider = ttsProvider
            self.openAICredentials = openAICredentials
            self.llmCredentials = llmCredentials
            self.llmConfigStore = llmConfigStore
            self.cache = cache
            self.fileSpeedup = fileSpeedup
            self.liveGraceSeconds = liveGraceSeconds
            self.language = language
            self.inputContext = inputContext
            self.now = now
        }
    }

    private let options: Options

    public init(options: Options) {
        self.options = options
    }

    public func run(scenario: Scenario, workDirectory: URL, sourceURL: URL? = nil) async throws -> ScenarioReport {
        let validated = try scenario.validated()
        try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        let started = options.now()

        let reportURL = workDirectory.appendingPathComponent("\(validated.id).report.json")
        let summaryURL = workDirectory.appendingPathComponent("\(validated.id).report.txt")
        try FixtureGenerator.checkOutputs([reportURL, summaryURL], sourceURL: sourceURL)
        let (audioURL, audioFromCache) = try await prepareAudio(
            scenario: validated, workDirectory: workDirectory, sourceURL: sourceURL
        )

        let fileSource = try FileAudioCaptureService(wavURL: audioURL, speedup: options.fileSpeedup)
        let serviceFailure = OSAllocatedUnfairLock<String?>(initialState: nil)
        let transcript = RealtimeTranscriptService(
            credentials: options.openAICredentials,
            audioService: fileSource,
            telemetryHook: { source, event in
                if source != "system", case .error = event {
                    serviceFailure.withLock { $0 = "transcription failed" }
                }
            }
        )
        let suggestions = LLMSuggestionService(
            credentials: options.llmCredentials,
            configStore: options.llmConfigStore,
            transcript: transcript,
            telemetryHook: { detail in
                if MeetingEvent.isFailureTelemetry(detail) || detail.hasPrefix("parse_failed") {
                    serviceFailure.withLock { $0 = detail }
                }
            }
        )
        let coordinator = MeetingCoordinator(
            components: .init(
                audio: fileSource,
                transcript: transcript,
                suggestions: suggestions,
                language: options.language ?? validated.language,
                inputContext: options.inputContext
            ),
            referenceDate: started
        )

        let eventStream = coordinator.events()
        let consumer = Task {
            var transcript = [ScenarioReport.CapturedTranscript]()
            var suggestions = [ScenarioReport.CapturedSuggestion]()
            for await event in eventStream {
                switch event {
                case .transcript(let payload):
                    transcript.append(
                        ScenarioReport.CapturedTranscript(
                            speaker: payload.speaker,
                            text: payload.text,
                            elapsedSeconds: payload.elapsedSeconds,
                            isFinal: payload.isFinal
                        )
                    )
                case .suggestion(let payload):
                    suggestions.append(
                        ScenarioReport.CapturedSuggestion(
                            title: payload.title,
                            body: payload.body,
                            reason: payload.reason,
                            elapsedSeconds: payload.elapsedSeconds
                        )
                    )
                case .error(let payload):
                    serviceFailure.withLock { $0 = payload.phase }
                case .lifecycle:
                    break
                }
            }
            return (transcript, suggestions)
        }

        await coordinator.start()

        if await coordinator.currentState == .listening {
            for await _ in fileSource.awaitCompletion() {
                await coordinator.notifyAudioEOF(detail: "file_source_complete")
                try? await Task.sleep(for: .seconds(max(options.liveGraceSeconds, 0)))
                break
            }
            await coordinator.stop()
        }
        let (capturedTranscript, capturedSuggestions) = await consumer.value
        try Task.checkCancellation()

        let finished = options.now()
        let durationSeconds = finished.timeIntervalSince(started)

        var expectations = Self.evaluate(
            scenario: validated,
            transcript: capturedTranscript,
            suggestions: capturedSuggestions
        )
        if let failure = serviceFailure.withLock({ $0 }) {
            expectations.append(.init(kind: "pipeline", needle: "successful run", satisfied: false, evidence: failure))
        }
        let satisfied = expectations.allSatisfy(\.satisfied)
        let summary = renderSummary(
            scenario: validated,
            audioPath: audioURL.path,
            cached: audioFromCache,
            expectations: expectations,
            transcriptCount: capturedTranscript.count,
            suggestionCount: capturedSuggestions.count
        )

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        let report = ScenarioReport(
            scenarioID: validated.id,
            language: validated.language,
            provider: options.ttsProvider.id,
            model: options.ttsProvider.model,
            llmMode: "live",
            audioCached: audioFromCache,
            audioPath: audioURL.path,
            durationSeconds: durationSeconds,
            transcript: capturedTranscript,
            suggestions: capturedSuggestions,
            expectations: expectations,
            satisfied: satisfied,
            summary: summary,
            generatedAtISO8601: formatter.string(from: finished)
        )

        try report.encoded.write(to: reportURL, options: .atomic)
        try Data(summary.utf8).write(to: summaryURL, options: .atomic)
        return report
    }

    private func prepareAudio(scenario: Scenario, workDirectory: URL, sourceURL: URL?) async throws -> (URL, Bool) {
        let generator = FixtureGenerator(provider: options.ttsProvider)
        let entry = try options.cache?.entry(
            for: scenario,
            providerID: options.ttsProvider.id,
            providerModel: options.ttsProvider.model
        )
        if let cache = options.cache, let entry {
            try FixtureGenerator.checkOutputs([entry.audioURL, entry.metadataURL], sourceURL: sourceURL)
            if cache.exists(entry) {
                let audio = workDirectory.appendingPathComponent(entry.audioURL.lastPathComponent)
                let metadata = workDirectory.appendingPathComponent(entry.metadataURL.lastPathComponent)
                try FixtureGenerator.checkOutputs([audio, metadata], sourceURL: sourceURL)
                try AudioFixtureCache.copy(from: entry.audioURL, to: audio)
                try AudioFixtureCache.copy(from: entry.metadataURL, to: metadata)
                return (audio, true)
            }
        }
        let generated = try await generator.generate(
            script: scenario.script, outputDirectory: workDirectory, sourceURL: sourceURL
        )
        if let entry { try options.cache?.write(generated: generated, into: entry) }
        return (generated.audioURL, false)
    }

    static func evaluate(
        scenario: Scenario,
        transcript: [ScenarioReport.CapturedTranscript],
        suggestions: [ScenarioReport.CapturedSuggestion]
    ) -> [ScenarioReport.ExpectationResult] {
        var results: [ScenarioReport.ExpectationResult] = []
        let transcriptBlob = transcript.filter(\.isFinal).map(\.text).joined(separator: "\n").lowercased()
        if transcriptBlob.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            results.append(.init(
                kind: "final_transcript", needle: "speech", satisfied: false,
                evidence: "no final transcription received"
            ))
        }
        for needle in scenario.expected.transcriptContains {
            let satisfied = transcriptBlob.contains(needle.lowercased())
            results.append(
                ScenarioReport.ExpectationResult(
                    kind: "transcript_contains",
                    needle: needle,
                    satisfied: satisfied,
                    evidence: satisfied ? "found in transcript" : "needle absent from final transcript"
                )
            )
        }
        let suggestionBlob = suggestions.map { "\($0.title)\n\($0.body)\n\($0.reason ?? "")" }
            .joined(separator: "\n").lowercased()
        for needle in scenario.expected.suggestionsShouldInclude {
            let satisfied = suggestionBlob.contains(needle.lowercased())
            results.append(
                ScenarioReport.ExpectationResult(
                    kind: "suggestions_should_include",
                    needle: needle,
                    satisfied: satisfied,
                    evidence: satisfied ? "found in suggestion text/body/reason" : "needle absent from emitted suggestions"
                )
            )
        }
        if let minCount = scenario.expected.minSuggestions {
            let satisfied = suggestions.count >= minCount
            results.append(
                ScenarioReport.ExpectationResult(
                    kind: "min_suggestions",
                    needle: "\(minCount)",
                    satisfied: satisfied,
                    evidence: "emitted=\(suggestions.count)"
                )
            )
        }
        if let maxCount = scenario.expected.maxSuggestions {
            let satisfied = suggestions.count <= maxCount
            results.append(
                ScenarioReport.ExpectationResult(
                    kind: "max_suggestions",
                    needle: "\(maxCount)",
                    satisfied: satisfied,
                    evidence: "emitted=\(suggestions.count)"
                )
            )
        }
        return results
    }

    private func renderSummary(
        scenario: Scenario,
        audioPath: String?,
        cached: Bool,
        expectations: [ScenarioReport.ExpectationResult],
        transcriptCount: Int,
        suggestionCount: Int
    ) -> String {
        var lines: [String] = []
        lines.append("scenario: \(scenario.id) [\(scenario.language)]")
        if let audioPath {
            lines.append("audio:    \(audioPath)\(cached ? " (cached)" : "")")
        }
        lines.append("provider: \(options.ttsProvider.id)/\(options.ttsProvider.model)")
        lines.append("pipeline: STT=openai/realtime LLM=live")
        lines.append("counts:   transcript=\(transcriptCount) suggestions=\(suggestionCount)")
        lines.append("expectations:")
        for result in expectations {
            let mark = result.satisfied ? "PASS" : "FAIL"
            lines.append("  [\(mark)] \(result.kind): \(result.needle)")
            if let evidence = result.evidence {
                lines.append("         \(evidence)")
            }
        }
        let allPass = expectations.allSatisfy(\.satisfied)
        lines.append("result:   \(allPass ? "SATISFIED" : "FAILED")")
        return lines.joined(separator: "\n") + "\n"
    }
}

public enum ScenarioRunnerError: Error, CustomStringConvertible {
    case audioGenerationFailed

    public var description: String {
        switch self {
        case .audioGenerationFailed: return "scenario audio could not be generated; check TTS provider/credentials"
        }
    }
}
