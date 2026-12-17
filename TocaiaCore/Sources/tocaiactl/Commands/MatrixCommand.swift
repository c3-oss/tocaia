import ArgumentParser
import Foundation
import TocaiaCore

struct MatrixCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "matrix",
        abstract: "Run model × scenario matrices against existing fixtures, producing JSON + ANSI reports.",
        subcommands: [Run.self, View.self, SampleConfig.self, ListTemplates.self]
    )
}

extension MatrixCommand {
    struct Run: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "run",
            abstract: "Run a matrix from a config file (or inline flags). Spawns `meeting run` per cell."
        )

        @Option(name: .long, help: "Path to matrix config JSON.")
        var config: String?

        @Option(name: .long, help: "Inline models (comma-separated providerID/modelID; e.g. xai/grok-4.3,openai/gpt-5.4-mini). Used when --config absent.")
        var models: String?

        @Option(name: .long, help: "Inline scenario IDs (comma-separated). Used when --config absent.")
        var scenarios: String?

        @Option(name: .long, help: "Fixtures directory.")
        var fixturesDir: String = "./fixtures"

        @Option(name: .long, help: "Output directory. Defaults to ./matrix-runs/<name>-<timestamp>/.")
        var outputDir: String?

        @Option(name: .long, help: "Temperature override (applies to all models that accept it).")
        var temperature: Double?

        @Option(name: .long, help: "Max-tokens override (max_completion_tokens for OpenAI gpt-5+).")
        var maxTokens: Int?

        @Option(name: .long, help: "Reasoning effort override (low|medium|high) for reasoning models.")
        var reasoningEffort: String?

        @Option(name: .long, help: "Report format (json|text|both).")
        var reportFormat: String = "both"

        @Flag(name: .long, help: "Exit non-zero on misses, hallucinations, parse failures or runtime errors.")
        var failOnMiss: Bool = false

        @Flag(name: .long, help: "Disable ANSI color in the text report.")
        var noColor: Bool = false

        @Option(name: .long, help: "Read-only settings snapshot (defaults to ~/.tocaia/config.json). Cells skip OAuth MCP servers.")
        var configFile: String?

        func run() async throws {
            try await CLI.withTerminationHandler { try runMatrix() }
        }

        private func runMatrix() throws {
            let matrix: MatrixConfig
            if let configPath = config {
                let url = URL(fileURLWithPath: configPath)
                matrix = try MatrixConfigIO.load(from: url)
            } else if let modelsCSV = models, let scenariosCSV = scenarios {
                matrix = try inlineMatrix(modelsCSV: modelsCSV, scenariosCSV: scenariosCSV)
            } else {
                throw ValidationError("provide --config <path> OR --models <csv> --scenarios <csv>")
            }

            let fixturesURL = URL(fileURLWithPath: fixturesDir, isDirectory: true).standardizedFileURL
            let outURL: URL
            if let outputDir = outputDir {
                outURL = URL(fileURLWithPath: outputDir, isDirectory: true).standardizedFileURL
            } else {
                let ts = ISO8601DateFormatter().string(from: Date())
                    .replacingOccurrences(of: ":", with: "-")
                outURL = URL(fileURLWithPath: "./matrix-runs/\(matrix.name)-\(ts)", isDirectory: true)
                    .standardizedFileURL
            }
            try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

            let configFileURL: URL
            if let cfPath = configFile {
                configFileURL = URL(fileURLWithPath: cfPath)
            } else {
                configFileURL = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent(".tocaia/config.json")
            }

            let format = reportFormat.lowercased()
            guard ["json", "text", "both"].contains(format) else {
                throw ValidationError("--report-format must be json, text or both")
            }
            let writeJSONReport = format != "text"
            let writeTextReport = format != "json"
            let reportJSONPath = outURL.appendingPathComponent("report.json")
            let reportTextPath = outURL.appendingPathComponent("report.txt")
            var reports = [URL]()
            if writeJSONReport { reports.append(reportJSONPath) }
            if writeTextReport { reports.append(reportTextPath) }
            try FixtureGenerator.checkOutputs(reports, sourceURL: configFileURL)
            try FixtureGenerator.checkOutputs(reports, sourceURL: config.map { URL(fileURLWithPath: $0) })

            let executablePath = currentExecutablePath()
            let options = MatrixRunnerOptions(
                executablePath: executablePath,
                fixturesDir: fixturesURL,
                outputDir: outURL,
                configFileURL: configFileURL,
                temperatureOverride: temperature,
                maxTokensOverride: maxTokens,
                reasoningEffortOverride: reasoningEffort,
                progressHandler: { line in
                    FileHandle.standardError.write(Data((line + "\n").utf8))
                }
            )

            let stderr = FileHandle.standardError
            stderr.write(Data("=== matrix run start \(matrix.name) ===\n".utf8))
            stderr.write(Data("models=\(matrix.models.map(\.id).joined(separator: ","))\n".utf8))
            stderr.write(Data("scenarios=\(matrix.scenarios.map(\.id).joined(separator: ","))\n".utf8))
            stderr.write(Data("output=\(outURL.path)\n".utf8))

            let runner = MatrixRunner(config: matrix, options: options)
            let report: MatrixReport
            do {
                report = try runner.run()
            } catch let err as MatrixRunnerError {
                stderr.write(Data("ERROR: \(err.description)\n".utf8))
                throw ExitCode.failure
            }

            try Task.checkCancellation()
            if writeJSONReport { try writeJSON(report: report, to: reportJSONPath) }
            if writeTextReport { try writeText(report: report, to: reportTextPath) }

            let rendered = ANSIRenderer.render(
                report: report,
                options: ANSIRendererOptions.detect(forceNoColor: noColor)
            )
            print(rendered)
            for output in reports {
                stderr.write(Data("\(output.lastPathComponent)=\(output.path)\n".utf8))
            }

            if failOnMiss {
                let bad = report.cells.contains { c in
                    c.verdict == .miss || c.verdict == .hallucination
                        || c.verdict == .parseFail || c.verdict == .error
                }
                if bad { throw ExitCode.failure }
            }
        }

        private func writeJSON(report: MatrixReport, to url: URL) throws {
            let data = try MatrixReportIO.encode(report)
            try data.write(to: url, options: [.atomic])
        }

        private func writeText(report: MatrixReport, to url: URL) throws {
            let opts = ANSIRendererOptions.detect(forceNoColor: true)
            let text = ANSIRenderer.render(report: report, options: opts)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }

        private func inlineMatrix(modelsCSV: String, scenariosCSV: String) throws -> MatrixConfig {
            let modelEntries: [MatrixConfig.ModelEntry] = try modelsCSV
                .split(separator: ",")
                .map { token in
                    let parts = token.trimmingCharacters(in: .whitespacesAndNewlines)
                        .split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
                    let providerID = parts.count == 2 ? parts[0].lowercased() : "openai"
                    guard let provider = LLMProviderID(rawValue: providerID),
                          let base = provider.defaultBaseURL, let id = parts.last, !id.isEmpty else {
                        throw ValidationError("Invalid inline model \(token). Use a built-in provider and model ID.")
                    }
                    return MatrixConfig.ModelEntry(
                        id: String(id),
                        providerID: provider.rawValue,
                        baseURL: base.absoluteString,
                        apiKeyEnv: provider.apiKeyEnv
                    )
                }
            let scenarioEntries = scenariosCSV
                .split(separator: ",")
                .map { MatrixConfig.ScenarioEntry(id: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            let inputContextEnv = ProcessInfo.processInfo.environment["TOCAIA_MATRIX_INPUT_CONTEXT"]
            let config = MatrixConfig(
                name: "inline",
                description: "Inline matrix from --models/--scenarios",
                models: modelEntries,
                scenarios: scenarioEntries,
                shared: .init(
                    speedup: 1.5,
                    language: ProcessInfo.processInfo.environment["TOCAIA_MATRIX_LANGUAGE"] ?? "pt-BR",
                    liveGraceSeconds: 60,
                    inputContext: inputContextEnv
                )
            )
            return try config.validated()
        }

        private func currentExecutablePath() -> String {
            if let p = Bundle.main.executablePath { return p }
            return CommandLine.arguments.first ?? "tocaiactl"
        }
    }

    struct View: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "view",
            abstract: "Open an interactive TUI viewer for a matrix report.json."
        )

        @Argument(help: "Path to report.json")
        var reportPath: String

        @Flag(name: .long, help: "Skip the TUI and print the ANSI report instead.")
        var noTui: Bool = false

        func run() async throws {
            let url = URL(fileURLWithPath: reportPath)
            let report = try MatrixReportIO.load(from: url)
            if noTui {
                let rendered = ANSIRenderer.render(
                    report: report,
                    options: ANSIRendererOptions.detect()
                )
                print(rendered)
                return
            }
            launchMatrixViewer(report: report)
        }
    }

    struct SampleConfig: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "sample-config",
            abstract: "Print a sample matrix config as JSON to stdout."
        )

        @Option(name: .long, help: "Matrix name to embed in the sample.")
        var name: String = "sample-matrix"

        func run() async throws {
            let config = MatrixConfigIO.sample(name: name)
            let data = try MatrixConfigIO.encode(config)
            if let text = String(data: data, encoding: .utf8) {
                print(text)
            }
        }
    }

    struct ListTemplates: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "list-templates",
            abstract: "List matrix templates under ./matrices/."
        )

        @Option(name: .long, help: "Directory to search.")
        var dir: String = "./matrices"

        func run() async throws {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            guard let items = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else {
                print("(no matrices/ directory)")
                return
            }
            let configs = items.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            if configs.isEmpty {
                print("(empty)")
                return
            }
            for url in configs {
                let name = url.deletingPathExtension().lastPathComponent
                let summary: String
                if let cfg = try? MatrixConfigIO.load(from: url) {
                    let modelsCount = cfg.models.count
                    let scenariosCount = cfg.scenarios.count
                    summary = "\(modelsCount) model(s) × \(scenariosCount) scenario(s)"
                        + (cfg.description.map { " — \($0)" } ?? "")
                } else {
                    summary = "(invalid)"
                }
                print("- \(name) \(summary)")
            }
        }
    }
}
