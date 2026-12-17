import ArgumentParser
import Foundation
import TocaiaCore

struct FixturesCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "fixtures",
        abstract: "Generate deterministic synthetic meeting audio for tests.",
        subcommands: [GenerateAudio.self, SampleScript.self]
    )
}

enum SampleLanguage: String, ExpressibleByArgument, CaseIterable {
    case ptBR = "pt-BR"
    case enUS = "en-US"
}

extension FixturesCommand {
    struct GenerateAudio: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "generate-audio",
            abstract: "Render a meeting script to a .wav file with a .json sidecar."
        )

        @Option(name: .long, help: "Path to meeting script JSON (pass `-` to read from stdin).")
        var script: String

        @Option(name: .long, help: "Output directory for <script-id>.wav and <script-id>.metadata.json.")
        var output: String

        @Option(name: .long, help: "TTS backend (openai|stub). Defaults to 'openai' (or ~/.tocaia/config.json tts.provider_id). 'stub' is debug-only: it emits sine-wave audio that will NOT transcribe.")
        var provider: TTSProviderID?

        @Option(name: .long, help: "TTS model. Defaults to ~/.tocaia/config.json tts.model, then 'tts-1' for openai.")
        var model: String?

        @Option(name: .long, help: "API key for the TTS provider. Falls back to env var, then ~/.tocaia/config.json (openai only).")
        var apiKey: String?

        @Option(name: .long, help: "Override base URL. Defaults to ~/.tocaia/config.json tts.base_url, then https://api.openai.com/v1.")
        var baseURL: String?

        @Option(name: .long, help: "Playback speed (0.25–4.0) for openai provider.")
        var speed: Double = 1.0

        @Option(name: .long, help: "Default silence (seconds) between turns when the script does not override it.")
        var gap: Double = 0.4

        func run() async throws {
            let scriptData = try loadScript(from: script)
            let meetingScript = try MeetingScriptIO.decode(scriptData)

            let ttsProvider = try makeProvider()
            let outputDirectory = URL(fileURLWithPath: output)
            let generator = FixtureGenerator(
                provider: ttsProvider,
                options: .init(interTurnGapSeconds: gap)
            )

            CLI.stderr(
                "fixtures generate-audio script=\(meetingScript.id) language=\(meetingScript.language) "
                + "provider=\(ttsProvider.id) model=\(ttsProvider.model) turns=\(meetingScript.turns.count)"
            )

            let fixture = try await generator.generate(
                script: meetingScript,
                outputDirectory: outputDirectory,
                sourceURL: script == "-" ? nil : URL(fileURLWithPath: script)
            )
            CLI.stderr(
                "wrote audio=\(fixture.audioURL.path) "
                + "metadata=\(fixture.metadataURL.path) "
                + "duration=\(String(format: "%.2f", fixture.metadata.durationSeconds))s"
            )
            CLI.stdout(fixture.audioURL.path)
        }

        private func loadScript(from path: String) throws -> Data {
            if path == "-" {
                return FileHandle.standardInput.readDataToEndOfFile()
            }
            let url = URL(fileURLWithPath: path)
            return try Data(contentsOf: url)
        }

        private func makeProvider() throws -> TTSProvider {
            let resolved = try TTSConfigResolver.resolve(
                providerFlag: provider,
                baseURLFlag: baseURL,
                modelFlag: model
            )
            switch resolved.provider {
            case .stub:
                CLI.stderr("WARNING: --provider stub emits sine-wave audio that will not transcribe via real STT.")
                return StubTTSProvider()
            case .openai:
                guard let base = resolved.baseURL else {
                    throw ValidationError("--base-url required for TTS provider 'openai'")
                }
                let key = try resolveSpeechKey(baseURL: base, flag: apiKey)
                return OpenAITTSProvider(
                    baseURL: base,
                    apiKey: key,
                    model: resolved.model,
                    speed: speed
                )
            }
        }
    }
}

extension FixturesCommand {
    struct SampleScript: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "sample-script",
            abstract: "Print a sample meeting script for the requested language."
        )

        @Option(name: .long, help: "Language (pt-BR|en-US).")
        var language: SampleLanguage = .ptBR

        @Option(name: .long, help: "Optional output path. Defaults to stdout.")
        var output: String?

        func run() async throws {
            let script: MeetingScript
            switch language {
            case .ptBR: script = SampleMeetingScripts.ptBR()
            case .enUS: script = SampleMeetingScripts.enUS()
            }
            let data = try MeetingScriptIO.encode(script)
            if let output {
                try data.write(to: URL(fileURLWithPath: output), options: .atomic)
                CLI.stderr("wrote sample script to \(output)")
            } else {
                if let text = String(data: data, encoding: .utf8) {
                    CLI.stdout(text)
                }
            }
        }
    }
}
