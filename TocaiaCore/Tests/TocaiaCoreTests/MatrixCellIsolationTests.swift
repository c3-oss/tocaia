import Darwin
import Foundation
import Testing
@testable import TocaiaCore

@Suite("Matrix subprocess isolation")
struct MatrixCellIsolationTests {
    @Test func timeoutAccountsForAudioSpeedAndGrace() throws {
        let wav = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: wav) }
        let pcm = Data(count: 24_000 * 2 * 2 * 4)
        try WAVWriter.encode(pcm: pcm, sampleRate: 24_000, channels: 2).write(to: wav)
        #expect(MatrixCellRun.timeoutSeconds(for: wav, shared: .init()) == 154)
        let fast = MatrixConfig.SharedSettings(speedup: 2, liveGraceSeconds: 3)
        #expect(MatrixCellRun.timeoutSeconds(for: wav, shared: fast) == 95)
        let clamped = MatrixConfig.SharedSettings(speedup: 8, liveGraceSeconds: 0)
        #expect(MatrixCellRun.timeoutSeconds(for: wav, shared: clamped) == 91)
    }

    @Test func cancellingMatrixStopsActiveChildAndSkipsRemainingCells() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = root.appendingPathComponent("config.json")
        let fake = root.appendingPathComponent("mock-meeting")
        let pidFile = fake.appendingPathExtension("pid")
        let secondRun = fake.appendingPathExtension("extra")
        try Data("{}".utf8).write(to: config)
        for id in ["first", "next"] {
            try Data().write(to: root.appendingPathComponent("\(id).wav"))
        }
        let script = """
        #!/bin/sh
        if test -f "$0.pid"; then
            printf '%s' second > "$0.extra"
            exit 0
        fi
        printf '%s' "$$" > "$0.pid"
        exec /bin/sleep 15
        """
        try Data(script.utf8).write(to: fake)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        let runner = MatrixRunner(
            config: .init(
                name: "cancel", models: [.init(id: "demo", providerID: "xai", baseURL: "https://api.x.ai/v1")],
                scenarios: [.init(id: "first"), .init(id: "next")]
            ),
            options: .init(executablePath: fake.path, fixturesDir: root, outputDir: root, configFileURL: config)
        )
        let run = Task.detached { try runner.run() }
        defer { run.cancel() }
        let deadline = ContinuousClock.now + .seconds(3)
        var launchedPID: pid_t?
        while launchedPID == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
            if let text = try? String(contentsOf: pidFile, encoding: .utf8) { launchedPID = pid_t(text) }
        }
        let pid = try #require(launchedPID)
        let started = ContinuousClock.now
        run.cancel()
        switch await run.result {
        case .failure(let error):
            #expect(error is CancellationError)
        case .success:
            Issue.record("A cancelled matrix produced a report")
        }
        #expect(ContinuousClock.now - started < .seconds(5))
        #expect(kill(pid, 0) == -1)
        #expect(!FileManager.default.fileExists(atPath: secondRun.path))
    }

    @Test func stalledChildIgnoringTerminationIsKilled() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = root.appendingPathComponent("config.json")
        let fake = root.appendingPathComponent("blocked-cli")
        try Data("{}".utf8).write(to: config)
        try Data().write(to: root.appendingPathComponent("demo.wav"))
        let script = """
        #!/bin/sh
        trap '' TERM
        printf '%s' "$$" > "$0.pid"
        exec /bin/sleep 30
        """
        try Data(script.utf8).write(to: fake)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        let runner = MatrixCellRun(
            executablePath: fake.path, fixturesDir: root, outputDir: root, configFileURL: config,
            timeoutOverride: 0.5
        )
        let started = ContinuousClock.now
        #expect(throws: MatrixCellRunError.timedOut(seconds: 0.5)) {
            try runner.run(
                model: .init(id: "demo", providerID: "xai", baseURL: "https://api.x.ai/v1"),
                scenario: .init(id: "demo"), shared: .init()
            )
        }
        #expect(ContinuousClock.now - started < .seconds(8))
        let pidText = try String(contentsOf: fake.appendingPathExtension("pid"), encoding: .utf8)
        let pid = try #require(pid_t(pidText))
        #expect(kill(pid, 0) == -1)
    }

    @Test func cellLogsSurviveAmbiguousModelNames() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = root.appendingPathComponent("config.json")
        try Data("{}".utf8).write(to: config)
        try Data().write(to: root.appendingPathComponent("demo.wav"))
        let runner = MatrixCellRun(executablePath: "/usr/bin/true", fixturesDir: root, outputDir: root, configFileURL: config)
        let results = try ["a/b", "a:b"].map { id in
            try runner.run(
                model: .init(id: id, providerID: "xai", baseURL: "https://api.x.ai/v1"),
                scenario: .init(id: "demo"),
                shared: .init()
            )
        }
        #expect(results[0].eventsLogPath != results[1].eventsLogPath)
        for result in results {
            let attributes = try FileManager.default.attributesOfItem(atPath: result.eventsLogPath.path)
            #expect(attributes[.posixPermissions] as? Int == 0o600)
        }
    }

    @Test func inheritedTuningIsRemovedWhileCredentialBindingsSurvive() {
        let root = FileManager.default.temporaryDirectory
        let runner = MatrixCellRun(executablePath: "", fixturesDir: root, outputDir: root)
        let credentials = [
            "TOCAIA_OPENAI_API_KEY": "speech",
            "TOCAIA_LLM_API_KEY": "dedicated",
            "TOCAIA_LLM_BASE_URL": "https://custom.example/v1",
            "TOCAIA_XAI_API_KEY": "provider",
        ]
        let inherited = credentials.merging([
            "TOCAIA_LLM_MODEL": "other-model",
            "TOCAIA_LLM_TEMPERATURE": "0.99",
            "TOCAIA_LLM_MAX_TOKENS": "1111",
            "TOCAIA_LLM_REASONING_EFFORT": "high",
        ]) { _, new in new }
        let model = MatrixConfig.ModelEntry(id: "demo", providerID: "xai", baseURL: "https://api.x.ai/v1")
        #expect(runner.childEnvironment(for: model, inherited: inherited) == credentials)
        let tuned = MatrixConfig.ModelEntry(
            id: model.id, providerID: model.providerID, baseURL: model.baseURL,
            temperature: 0.4, maxTokens: 500, reasoningEffort: "low"
        )
        let override = MatrixCellRun(executablePath: "", fixturesDir: root, outputDir: root, temperatureOverride: 0.1)
        let env = override.childEnvironment(for: tuned, inherited: inherited)
        #expect(env["TOCAIA_LLM_TEMPERATURE"] == "0.1")
        #expect(env["TOCAIA_LLM_MAX_TOKENS"] == "500")
        #expect(env["TOCAIA_LLM_REASONING_EFFORT"] == "low")
    }

    @Test(arguments: [false, true])
    func modelSettingsTravelByArguments(concurrentEdit: Bool) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let config = root.appendingPathComponent("alternate config.json")
        let fake = root.appendingPathComponent("mock-cli")
        let original = Data("{  \"version\": 1 }\n".utf8)
        try original.write(to: config)
        try Data().write(to: root.appendingPathComponent("demo.wav"))
        let edit = concurrentEdit ? #"printf '%s' '{"version":2}' > "$path""# : ""
        let script = """
        #!/bin/sh
        set -eu
        test "$1" = meeting && test "$2" = run || exit 1
        shift 2
        while test "$#" -gt 0; do
            case "$1" in
              --config-file) path=$2 ;;
              --provider) provider=$2 ;;
              --model) model=$2 ;;
              --base-url) url=$2 ;;
              --api-key-env) name=$2 ;;
              --api-key) exit 2 ;;
            esac
            shift 2
        done
        test "$provider" = xai
        test "$model" = test-model
        test "$url" = https://api.x.ai/v1
        test "$name" = TOCAIA_XAI_API_KEY
        test "$(cat "$path")" = '{  "version": 1 }'
        set +u
        test -z "$TOCAIA_LLM_MODEL$TOCAIA_LLM_TEMPERATURE$TOCAIA_LLM_MAX_TOKENS$TOCAIA_LLM_REASONING_EFFORT"
        \(edit)
        """
        try Data(script.utf8).write(to: fake)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        let runner = MatrixCellRun(executablePath: fake.path, fixturesDir: root, outputDir: root, configFileURL: config)
        let result = try runner.run(
            model: .init(id: "test-model", providerID: "xai", baseURL: "https://api.x.ai/v1", apiKeyEnv: "TOCAIA_XAI_API_KEY"),
            scenario: .init(id: "demo"),
            shared: .init()
        )
        #expect(result.exitCode == 0)
        let expected = concurrentEdit ? Data(#"{"version":2}"#.utf8) : original
        #expect(try Data(contentsOf: config) == expected)
    }
}
