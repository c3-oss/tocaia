import AVFAudio
import Darwin
import Foundation

public enum MatrixCellRunError: Error, CustomStringConvertible, Equatable {
    case fixtureMissing(scenarioID: String, expectedPath: String)
    case providerUnknown(String)
    case configSnapshotFailed(String)
    case spawnFailed(String)
    case invalidTimeout
    case timedOut(seconds: TimeInterval)

    public var description: String {
        switch self {
        case .fixtureMissing(let id, let path):
            return "fixture audio missing for scenario \(id) at \(path) — generate via /tocaia-fixture"
        case .providerUnknown(let p):
            return "unknown LLM provider id \(p)"
        case .configSnapshotFailed(let m):
            return "could not read configuration: \(m)"
        case .spawnFailed(let m):
            return "failed to spawn meeting run subprocess: \(m)"
        case .invalidTimeout:
            return "invalid meeting run timeout"
        case .timedOut(let seconds):
            return String(format: "meeting run timed out after %.2f seconds", seconds)
        }
    }
}

public struct MatrixCellRunResult: Sendable {
    public let events: MatrixJSONLEvents
    public let exitCode: Int32
    public let wallClockSec: Double
    public let stderrTail: String
    public let eventsLogPath: URL
}

public struct MatrixCellRun: Sendable {
    public let executablePath: String
    public let fixturesDir: URL
    public let outputDir: URL
    public let configFileURL: URL
    public let temperatureOverride: Double?
    public let maxTokensOverride: Int?
    public let reasoningEffortOverride: String?
    private let timeoutOverride: TimeInterval?

    public init(
        executablePath: String,
        fixturesDir: URL,
        outputDir: URL,
        configFileURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".tocaia/config.json"),
        temperatureOverride: Double? = nil,
        maxTokensOverride: Int? = nil,
        reasoningEffortOverride: String? = nil,
        timeoutOverride: TimeInterval? = nil
    ) {
        self.executablePath = executablePath
        self.fixturesDir = fixturesDir
        self.outputDir = outputDir
        self.configFileURL = configFileURL
        self.temperatureOverride = temperatureOverride
        self.maxTokensOverride = maxTokensOverride
        self.reasoningEffortOverride = reasoningEffortOverride
        self.timeoutOverride = timeoutOverride
    }

    public func run(
        model: MatrixConfig.ModelEntry,
        scenario: MatrixConfig.ScenarioEntry,
        shared: MatrixConfig.SharedSettings
    ) throws -> MatrixCellRunResult {
        try Task.checkCancellation()
        guard LLMProviderID(rawValue: model.providerID) != nil else {
            throw MatrixCellRunError.providerUnknown(model.providerID)
        }
        guard FileManager.default.isReadableFile(atPath: configFileURL.path) else {
            throw MatrixCellRunError.configSnapshotFailed(configFileURL.path)
        }
        let fixtureWAV = fixturesDir.appendingPathComponent("\(scenario.id).wav")
        guard FileManager.default.fileExists(atPath: fixtureWAV.path) else {
            throw MatrixCellRunError.fixtureMissing(
                scenarioID: scenario.id,
                expectedPath: fixtureWAV.path
            )
        }

        let stem = "\(sanitize(model.id))-\(sanitize(scenario.id))-\(UUID().uuidString)"
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let jsonlURL = outputDir.appendingPathComponent("\(stem).jsonl")
        let stderrURL = outputDir.appendingPathComponent("\(stem).stderr")
        let outputs = [jsonlURL, stderrURL]
        for source in [configFileURL, fixtureWAV] {
            try FixtureGenerator.checkOutputs(outputs, sourceURL: source)
        }
        for output in outputs {
            try Data().write(to: output, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: output.path)
        }

        var args: [String] = [
            "meeting", "run",
            "--config-file", configFileURL.path,
            "--provider", model.providerID,
            "--model", model.id,
            "--base-url", model.baseURL,
            "--audio-source", "file:\(fixtureWAV.path)",
            "--events-log", jsonlURL.path,
            "--output", "jsonl",
        ]
        if let lang = shared.language { args += ["--language", lang] }
        if let speedup = shared.speedup { args += ["--speedup", String(speedup)] }
        if let grace = shared.liveGraceSeconds {
            args += ["--live-grace-seconds", String(grace)]
        }
        if let ctx = shared.inputContext, !ctx.isEmpty {
            args += ["--input-context", ctx]
        }

        if let name = model.apiKeyEnv, !name.isEmpty {
            args += ["--api-key-env", name]
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executablePath)
        proc.arguments = args
        proc.environment = childEnvironment(for: model, inherited: ProcessInfo.processInfo.environment)
        let stderrHandle = try FileHandle(forWritingTo: stderrURL)
        defer { try? stderrHandle.close() }
        proc.standardError = stderrHandle
        proc.standardOutput = FileHandle.nullDevice

        let timeout = timeoutOverride ?? Self.timeoutSeconds(for: fixtureWAV, shared: shared)
        guard timeout > 0, timeout < Double(Int.max) / 1_000_000_000 else {
            throw MatrixCellRunError.invalidTimeout
        }
        let exited = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in exited.signal() }
        try Task.checkCancellation()
        let start = ContinuousClock.now
        do {
            try proc.run()
        } catch {
            throw MatrixCellRunError.spawnFailed(String(describing: error))
        }
        let deadline = DispatchTime.now() + timeout
        while !Task.isCancelled, DispatchTime.now() < deadline {
            let poll = DispatchTime.now() + .milliseconds(250)
            if exited.wait(timeout: min(deadline, poll)) == .success { break }
        }
        if proc.isRunning {
            proc.terminate()
            if exited.wait(timeout: .now() + 5) == .timedOut, proc.isRunning, proc.processIdentifier > 0 {
                kill(proc.processIdentifier, SIGKILL)
                _ = exited.wait(timeout: .now() + 1)
            }
            try Task.checkCancellation()
            throw MatrixCellRunError.timedOut(seconds: timeout)
        }
        try Task.checkCancellation()
        let elapsed = ContinuousClock.now - start
        let wallClockSec = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18

        let events: MatrixJSONLEvents
        if FileManager.default.fileExists(atPath: jsonlURL.path) {
            events = (try? MatrixJSONLParser.loadFile(at: jsonlURL)) ?? MatrixJSONLEvents()
        } else {
            events = MatrixJSONLEvents()
        }
        let stderrTail: String
        if let data = try? Data(contentsOf: stderrURL),
           let text = String(data: data, encoding: .utf8) {
            stderrTail = String(text.suffix(800))
        } else {
            stderrTail = ""
        }

        return MatrixCellRunResult(
            events: events,
            exitCode: proc.terminationStatus,
            wallClockSec: wallClockSec,
            stderrTail: stderrTail,
            eventsLogPath: jsonlURL
        )
    }

    func childEnvironment(for model: MatrixConfig.ModelEntry, inherited: [String: String]) -> [String: String] {
        var env = inherited
        // TOCAIA_LLM_BASE_URL binds generic keys. The endpoint itself comes from --base-url.
        env["TOCAIA_LLM_MODEL"] = nil
        env["TOCAIA_LLM_TEMPERATURE"] = (temperatureOverride ?? model.temperature).map { String($0) }
        env["TOCAIA_LLM_MAX_TOKENS"] = (maxTokensOverride ?? model.maxTokens).map { String($0) }
        env["TOCAIA_LLM_REASONING_EFFORT"] = reasoningEffortOverride ?? model.reasoningEffort
        return env
    }

    static func timeoutSeconds(for fixture: URL, shared: MatrixConfig.SharedSettings) -> TimeInterval {
        let duration: TimeInterval
        if let file = try? AVAudioFile(forReading: fixture), file.fileFormat.sampleRate > 0 {
            duration = Double(file.length) / file.fileFormat.sampleRate
        } else {
            duration = 0
        }
        let playback = duration / max(0.1, min(shared.speedup ?? 1, 4))
        return playback + (shared.liveGraceSeconds ?? 60) + max(90, playback * 0.1)
    }

    private func sanitize(_ raw: String) -> String {
        String(raw.prefix(96).map { character in
            character.isASCII && (character.isLetter || character.isNumber || "-_.".contains(character))
                ? character : "_"
        })
    }
}
