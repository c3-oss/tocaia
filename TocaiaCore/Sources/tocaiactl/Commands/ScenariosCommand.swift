import ArgumentParser
import Foundation
import TocaiaCore

struct ScenariosCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "scenarios",
        abstract: "Run end-to-end scenarios against real OpenAI Realtime STT + LLM with a deterministic TTS-generated audio source.",
        subcommands: [Run.self, SampleScenario.self, ListSamples.self]
    )
}

enum SampleScenarioID: String, ExpressibleByArgument, CaseIterable {
    case pricingPT = "pricing-architecture-review-pt-br"
    case postmortemEN = "incident-postmortem-en-us"

    var scenario: Scenario {
        switch self {
        case .pricingPT:    return SampleScenarios.ptBRPricing()
        case .postmortemEN: return SampleScenarios.enUSPostmortem()
        }
    }
}

extension ScenariosCommand {
    struct Run: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "run",
            abstract: "Generate fixture audio, feed it through real OpenAI Realtime STT + LLM, evaluate expectations, write artifacts."
        )

        @Option(name: .long, help: "Path to scenario JSON. Pass `-` to read from stdin. Mutually exclusive with --sample.")
        var scenario: String?

        @Option(name: .long, help: "Name of a built-in sample scenario. Mutually exclusive with --scenario.")
        var sample: SampleScenarioID?

        @Option(name: .long, help: "Output directory for audio, sidecar, and reports.")
        var output: String

        @Option(name: .long, help: "TTS provider (openai|stub). Defaults to ~/.tocaia/config.json tts.provider_id, then 'openai'. Use 'stub' only when debugging the runner; sine-wave audio will NOT transcribe.")
        var ttsProvider: TTSProviderID?

        @Option(name: .long, help: "TTS model. Defaults to ~/.tocaia/config.json tts.model, then 'tts-1' for openai.")
        var ttsModel: String?

        @Option(name: .long, help: "API key for the TTS provider (openai).")
        var apiKey: String?

        @Option(name: .long, help: "Override TTS base URL. Defaults to ~/.tocaia/config.json tts.base_url.")
        var baseURL: String?

        @Option(name: .long, help: "Cache directory for generated audio. Pass empty string to disable caching.")
        var cacheDir: String?

        @Option(name: .long, help: "File-source playback speedup (1.0 = real time, max 4.0). Lower if STT VAD is producing one giant final.")
        var speedup: Double = 1.0

        @Option(name: .long, help: "Grace seconds after file audio EOF before stopping the coordinator (covers late STT finals plus the suggestion debounce and a tool-using LLM flush).")
        var liveGraceSeconds: Double = 60

        @Option(name: .long, help: "Override transcript language (defaults to scenario.language).")
        var language: String?

        @Option(name: .long, help: "Initial meeting context passed to LLMSuggestionService.")
        var inputContext: String?

        @Flag(name: .long, help: "Disable audio caching even if --cache-dir is set.")
        var noCache: Bool = false

        @Flag(name: .long, help: "Exit with non-zero status when any expectation fails.")
        var failOnExpectation: Bool = false

        func validate() throws {
            guard speedup.isFinite, speedup > 0, (0..<Double(Int64.max)).contains(liveGraceSeconds) else {
                throw ValidationError("Use a positive speedup and a finite, nonnegative grace period.")
            }
        }

        func run() async throws {
            if (scenario == nil) == (sample == nil) {
                throw ValidationError("pass exactly one of --scenario or --sample")
            }

            let scenarioValue: Scenario
            if let scenario {
                let data: Data = (scenario == "-")
                    ? FileHandle.standardInput.readDataToEndOfFile()
                    : try Data(contentsOf: URL(fileURLWithPath: scenario))
                scenarioValue = try ScenarioIO.decode(data)
            } else if let sample {
                scenarioValue = sample.scenario
            } else {
                throw ValidationError("scenario missing")
            }

            let provider = try makeTTSProvider()
            let cache = makeCache()
            let outputURL = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

            let credentials = try MeetingCredentials(
                saved: ConfigFileStore.shared.current,
                options: ChatOptions.parse([])
            )
            let llmConfig = credentials.config.current

            let runner = ScenarioRunner(
                options: .init(
                    ttsProvider: provider,
                    openAICredentials: credentials.speech,
                    llmCredentials: credentials.chat,
                    llmConfigStore: credentials.config,
                    cache: cache,
                    fileSpeedup: speedup,
                    liveGraceSeconds: liveGraceSeconds,
                    language: language,
                    inputContext: inputContext
                )
            )
            CLI.stderr(
                "scenarios run id=\(scenarioValue.id) language=\(scenarioValue.language) "
                + "tts=\(provider.id)/\(provider.model) stt=openai/realtime llm=\(llmConfig.providerID.rawValue)/\(llmConfig.model) "
                + "cache=\(cache?.directory.path ?? "<disabled>") speedup=\(speedup)"
            )
            CLI.stderr("WARNING: this run will spend OpenAI Realtime + LLM credits.")
            let sourceURL = scenario.flatMap { $0 == "-" ? nil : URL(fileURLWithPath: $0) }
            let report = try await runner.run(scenario: scenarioValue, workDirectory: outputURL, sourceURL: sourceURL)
            CLI.stderr("report=\(outputURL.appendingPathComponent("\(scenarioValue.id).report.json").path)")
            CLI.stdout(report.summary)
            if failOnExpectation && !report.satisfied {
                throw ExitCode(2)
            }
        }

        private func makeTTSProvider() throws -> TTSProvider {
            let resolved = try TTSConfigResolver.resolve(
                providerFlag: ttsProvider,
                baseURLFlag: baseURL,
                modelFlag: ttsModel
            )
            switch resolved.provider {
            case .stub:
                CLI.stderr("WARNING: --tts-provider stub generates sine-wave audio that will NOT transcribe; STT output will be empty.")
                return StubTTSProvider()
            case .openai:
                guard let base = resolved.baseURL else {
                    throw ValidationError("--base-url required for TTS provider 'openai'")
                }
                let key = try resolveSpeechKey(baseURL: base, flag: apiKey)
                return OpenAITTSProvider(
                    baseURL: base,
                    apiKey: key,
                    model: resolved.model
                )
            }
        }

        private func makeCache() -> AudioFixtureCache? {
            if noCache { return nil }
            if let cacheDir, cacheDir.isEmpty { return nil }
            let directory: URL
            if let cacheDir {
                directory = URL(fileURLWithPath: cacheDir)
            } else {
                directory = AudioFixtureCache.defaultDirectory()
            }
            return AudioFixtureCache(directory: directory)
        }
    }
}

extension ScenariosCommand {
    struct SampleScenario: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "sample",
            abstract: "Print a built-in sample scenario as JSON."
        )

        @Option(name: .long, help: "Sample scenario id.")
        var name: SampleScenarioID = .pricingPT

        @Option(name: .long, help: "Optional output path. Defaults to stdout.")
        var output: String?

        func run() async throws {
            let scenario = name.scenario
            let data = try ScenarioIO.encode(scenario)
            if let output {
                try data.write(to: URL(fileURLWithPath: output), options: .atomic)
                CLI.stderr("wrote sample scenario to \(output)")
            } else if let text = String(data: data, encoding: .utf8) {
                CLI.stdout(text)
            }
        }
    }

    struct ListSamples: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "list-samples",
            abstract: "List built-in sample scenario ids."
        )

        func run() async throws {
            for sample in SampleScenarioID.allCases {
                CLI.stdout("\(sample.rawValue)\t\(sample.scenario.language)")
            }
        }
    }
}
