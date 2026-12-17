import Foundation

public enum MatrixRunnerError: Error, CustomStringConvertible {
    case fixtureMissing(scenarioID: String, expectedPath: String)
    case configMissing(URL)
    case invalidExpectations(scenarioID: String, reason: String)
    case writeFailed(String)

    public var description: String {
        switch self {
        case .fixtureMissing(let id, let path):
            return "fixture audio missing for scenario \(id) at \(path)"
        case .configMissing(let url):
            return "~/.tocaia/config.json not found at \(url.path); run `tocaiactl creds set` first"
        case .invalidExpectations(let id, let reason):
            return "invalid expectations for scenario \(id): \(reason)"
        case .writeFailed(let msg):
            return "failed to write matrix output: \(msg)"
        }
    }
}

public struct MatrixRunnerOptions: Sendable {
    public let executablePath: String
    public let fixturesDir: URL
    public let outputDir: URL
    public let configFileURL: URL
    public let temperatureOverride: Double?
    public let maxTokensOverride: Int?
    public let reasoningEffortOverride: String?
    public let progressHandler: (@Sendable (String) -> Void)?

    public init(
        executablePath: String,
        fixturesDir: URL,
        outputDir: URL,
        configFileURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".tocaia/config.json"),
        temperatureOverride: Double? = nil,
        maxTokensOverride: Int? = nil,
        reasoningEffortOverride: String? = nil,
        progressHandler: (@Sendable (String) -> Void)? = nil
    ) {
        self.executablePath = executablePath
        self.fixturesDir = fixturesDir
        self.outputDir = outputDir
        self.configFileURL = configFileURL
        self.temperatureOverride = temperatureOverride
        self.maxTokensOverride = maxTokensOverride
        self.reasoningEffortOverride = reasoningEffortOverride
        self.progressHandler = progressHandler
    }
}

public struct MatrixRunner: Sendable {
    public let config: MatrixConfig
    public let options: MatrixRunnerOptions

    public init(config: MatrixConfig, options: MatrixRunnerOptions) {
        self.config = config
        self.options = options
    }

    public func run() throws -> MatrixReport {
        try Task.checkCancellation()
        _ = try config.validated()
        guard FileManager.default.fileExists(atPath: options.configFileURL.path) else {
            throw MatrixRunnerError.configMissing(options.configFileURL)
        }
        try FileManager.default.createDirectory(at: options.outputDir, withIntermediateDirectories: true)

        let cellRunner = MatrixCellRun(
            executablePath: options.executablePath,
            fixturesDir: options.fixturesDir,
            outputDir: options.outputDir,
            configFileURL: options.configFileURL,
            temperatureOverride: options.temperatureOverride,
            maxTokensOverride: options.maxTokensOverride,
            reasoningEffortOverride: options.reasoningEffortOverride
        )

        for s in config.scenarios {
            try Task.checkCancellation()
            let wav = options.fixturesDir.appendingPathComponent("\(s.id).wav")
            if !FileManager.default.fileExists(atPath: wav.path) {
                throw MatrixRunnerError.fixtureMissing(scenarioID: s.id, expectedPath: wav.path)
            }
        }

        var expectationsByScenario: [String: MatrixExpectations] = [:]
        for s in config.scenarios {
            try Task.checkCancellation()
            do {
                if let exp = try MatrixExpectationsIO.load(
                    scenarioID: s.id,
                    fixturesDir: options.fixturesDir
                ) {
                    expectationsByScenario[s.id] = exp
                }
            } catch {
                throw MatrixRunnerError.invalidExpectations(scenarioID: s.id, reason: String(describing: error))
            }
        }

        let started = Date()
        var cells: [MatrixCell] = []
        let total = config.models.count * config.scenarios.count
        var idx = 0
        for model in config.models {
            for scenario in config.scenarios {
                try Task.checkCancellation()
                idx += 1
                let label = model.displayLabel
                options.progressHandler?("[\(idx)/\(total)] \(label) × \(scenario.id) …")
                let cellStart = Date()
                let cell: MatrixCell
                do {
                    let result = try cellRunner.run(
                        model: model,
                        scenario: scenario,
                        shared: config.shared
                    )
                    cell = try Self.makeCell(
                        model: model, scenarioID: scenario.id, result: result,
                        expectations: expectationsByScenario[scenario.id]
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    cell = MatrixCell(
                        modelID: model.id,
                        modelLabel: label,
                        scenarioID: scenario.id,
                        verdict: .error,
                        metrics: MatrixCellMetrics(),
                        errorMessage: String(describing: error),
                        wallClockSec: Date().timeIntervalSince(cellStart)
                    )
                }
                let v = cell.verdict.rawValue
                let totalStr = cell.metrics.totalSec.map { String(format: "%.1fs", $0) } ?? "?"
                options.progressHandler?(
                    "    → \(v) (\(totalStr), \(cell.metrics.toolCallCount) tools)"
                )
                cells.append(cell)
            }
        }
        try Task.checkCancellation()
        let finished = Date()
        let aggregates = MatrixAggregates.compute(cells: cells)
        return MatrixReport(
            name: config.name,
            description: config.description,
            startedAt: started,
            finishedAt: finished,
            configHash: config.sha256Hex(),
            cells: cells,
            aggregates: aggregates
        )
    }

    static func makeCell(
        model: MatrixConfig.ModelEntry,
        scenarioID: String,
        result: MatrixCellRunResult,
        expectations: MatrixExpectations?
    ) throws -> MatrixCell {
        let observation = MatrixMetricsExtractor.observation(from: result.events)
        let verdict: MatrixVerdict
        let failure: String?
        if let error = observation.errorMessage {
            (verdict, failure) = (.error, error)
        } else if result.exitCode != 0 {
            (verdict, failure) = (.error, "meeting run exited with status \(result.exitCode)")
        } else if let error = result.events.playbackFailure {
            (verdict, failure) = (.error, error)
        } else if let expectations {
            (verdict, failure) = try expectations.assessment(of: observation)
        } else {
            failure = nil
            if observation.parseFailedSnippet != nil { verdict = .parseFail }
            else if observation.emittedPayload { verdict = .ungraded }
            else if observation.skipReason != nil { verdict = .skip }
            else { verdict = .none }
        }

        return MatrixCell(
            modelID: model.id,
            modelLabel: model.displayLabel,
            scenarioID: scenarioID,
            verdict: verdict,
            metrics: MatrixMetricsExtractor.metrics(from: result.events),
            suggestionTitle: observation.suggestionTitle,
            suggestionBody: observation.suggestionBody,
            suggestionReason: observation.suggestionReason,
            errorMessage: failure,
            diagnostics: observation.diagnostics.isEmpty ? nil : observation.diagnostics,
            skipReason: observation.skipReason,
            parseFailSnippet: observation.parseFailedSnippet,
            exitCode: result.exitCode,
            wallClockSec: result.wallClockSec,
            eventsLogPath: result.eventsLogPath.path
        )
    }
}
