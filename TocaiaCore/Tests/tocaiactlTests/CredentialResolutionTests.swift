import ArgumentParser
import Darwin
import Foundation
import Testing
import TocaiaCore
@testable import tocaiactl

@Suite("CLI credential selection")
struct CredentialResolutionTests {
    private let saved = ConfigFileStore.Config(
        credentials: .init(openAIAPIKey: "speech-stored", llmAPIKey: "chat-stored"),
        llm: .init(providerID: .xai, baseURL: URL(string: "https://api.x.ai/v1")!, model: "saved")
    )

    @Test func genericChatOverridesStayOutOfSpeech() throws {
        let environment = ["TOCAIA_LLM_API_KEY": "chat-environment"]
        let credentials = try MeetingCredentials(saved: saved, options: ChatOptions.parse([]), environment: environment)
        #expect(credentials.speech.currentKey() == "speech-stored")
        #expect(credentials.chat.currentKey() == "chat-environment")
        let resolver = APIKeyResolver(saved: .default, environment: environment)
        #expect(throws: (any Error).self) { try resolver.speechKey() }
    }

    @Test func storedSpeechKeyAlsoServesOpenAIChat() throws {
        let options = try ChatOptions.parse(["--provider", "openai"])
        let credentials = try MeetingCredentials(saved: saved, options: options, environment: [:])
        #expect(credentials.chat.currentKey() == "speech-stored")
        #expect(credentials.config.current.baseURL == LLMProviderID.openai.defaultBaseURL)
        #expect(credentials.config.current.model == LLMProviderID.openai.defaultModel)
    }

    @Test func precedenceAcrossCommands() throws {
        let environment = [
            "TOCAIA_XAI_API_KEY": "chat-provider",
            "TOCAIA_LLM_API_KEY": "chat-generic",
            "TOCAIA_LLM_MODEL": "from-env",
            "TOCAIA_OPENAI_API_KEY": "speech-environment",
        ]
        let options = try ChatOptions.parse([])
        let credentials = try MeetingCredentials(saved: saved, options: options, environment: environment)
        #expect(credentials.speech.currentKey() == "speech-environment")
        #expect(credentials.chat.currentKey() == "chat-provider")
        #expect(credentials.config.current.model == "from-env")
        let explicit = try ChatOptions.parse(["--api-key", "chat-flag", "--model", "flag-model"])
        let resolved = try explicit.resolve(saved: saved, environment: environment)
        #expect(resolved.key == "chat-flag")
        #expect(resolved.config.model == "flag-model")
    }

    @Test func endpointOverrideRequiresMatchingKey() throws {
        let options = try ChatOptions.parse(["--base-url", "https://custom.example/v1"])
        let environment = ["TOCAIA_XAI_API_KEY": "provider", "TOCAIA_LLM_API_KEY": "generic"]
        #expect(throws: (any Error).self) {
            try options.resolve(saved: saved, environment: environment)
        }
        #expect(throws: (any Error).self) {
            try options.resolve(saved: saved, keyEnv: "TOCAIA_XAI_API_KEY", environment: environment)
        }
        let paired = environment.merging(["TOCAIA_LLM_BASE_URL": "https://custom.example/v1"]) { _, new in new }
        let resolved = try ChatOptions.parse([]).resolve(saved: saved, environment: paired)
        #expect(resolved.config.baseURL.host == "custom.example")
        #expect(resolved.key == "generic")
        let speech = APIKeyResolver(saved: saved, environment: environment)
        #expect(throws: (any Error).self) { try speech.speechKey(baseURL: resolved.config.baseURL) }
        #expect(try speech.speechKey(baseURL: resolved.config.baseURL, flag: "dedicated") == "dedicated")
    }

    @Test func matrixCanOnlySelectKeysForTheRequestedOrigin() throws {
        let options = try ChatOptions.parse([
            "--provider", "custom", "--base-url", "https://custom.example/v1", "--model", "demo"
        ])
        let environment = [
            "PATH": "unrelated", "TOCAIA_OPENAI_API_KEY": "speech", "TOCAIA_CUSTOM_LOCAL_API_KEY": "dedicated"
        ]
        for name in environment.keys {
            #expect(throws: (any Error).self) {
                try options.resolve(saved: saved, keyEnv: name, environment: environment)
            }
        }
        var paired = environment
        paired["TOCAIA_CUSTOM_LOCAL_BASE_URL"] = "https://custom.example"
        let resolved = try options.resolve(saved: saved, keyEnv: "TOCAIA_CUSTOM_LOCAL_API_KEY", environment: paired)
        #expect(resolved.key == "dedicated")
    }

    @Test func eventLogProtectsInputsAndClearsPreviousRun() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = Data("existing".utf8)
        try bytes.write(to: url)
        let command = try MeetingCommand.Run.parse(["--config-file", url.path, "--events-log", url.path])
        #expect(throws: (any Error).self) { try command.openEventsLog(audioPath: nil) }
        let direct = try MeetingCommand.Run.parse(["--events-log", url.path])
        #expect(throws: (any Error).self) { try direct.openEventsLog(audioPath: url.path) }
        #expect(try Data(contentsOf: url) == bytes)
        let handle = try direct.openEventsLog(audioPath: nil)
        try handle?.close()
        #expect(try Data(contentsOf: url).isEmpty)
    }

    @Test func snapshotExcludesOAuthWithoutEditingTheFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let endpoint = URL(string: "https://mcp.example/test")!
        let stdio = MCPServerConfig(name: "local", transport: .stdio(.init(executableURL: URL(fileURLWithPath: "/usr/bin/true"))))
        let plain = MCPServerConfig(name: "public", transport: .http(.init(url: endpoint)))
        let bearer = MCPServerConfig(name: "static", transport: .http(.init(url: endpoint, auth: .bearer(token: "fixture"))))
        let expired = MCPOAuthTokenBundle(
            accessToken: "fixture", refreshToken: "fixture", expiresAt: Date(timeIntervalSince1970: 1)
        )
        let oauth = MCPServerConfig(
            name: "rotating", transport: .http(.init(url: endpoint, auth: .oauth(.init(tokenBundle: expired))))
        )
        let pending = MCPServerConfig(name: "pending", transport: .http(.init(url: endpoint, auth: .oauth(.init()))))
        var original = saved
        original.mcp.customServers = [stdio, oauth, plain, pending, bearer]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let bytes = try encoder.encode(original)
        try bytes.write(to: url)

        let command = try MeetingCommand.Run.parse(["--config-file", url.path])
        let settings = try command.loadSettings()
        #expect(settings.current.mcp.customServers == [stdio, plain, bearer])
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func cancellingPendingMCPBootReapsItsProcess() async throws {
        let pidFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: pidFile) }
        let config = MCPServerConfig(
            name: "blocked", executableURL: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", #"printf '%s' "$$" > "$1"; exec /bin/sleep 15"#, "blocked", pidFile.path],
            environment: [:], handshakeTimeout: 10, maxRestarts: 0
        )
        let boot = Task {
            try await MCPHostBootstrap.boot(configs: [config], telemetry: NoopMCPTelemetry())
        }
        defer { boot.cancel() }
        let deadline = ContinuousClock.now + .seconds(3)
        var launchedPID: pid_t?
        while launchedPID == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
            if let text = try? String(contentsOf: pidFile, encoding: .utf8) { launchedPID = pid_t(text) }
        }
        let pid = try #require(launchedPID)
        let started = ContinuousClock.now
        boot.cancel()
        switch await boot.result {
        case .failure(let error):
            #expect(error is CancellationError)
        case .success(let host):
            await host.shutdown()
            Issue.record("Cancelled MCP bootstrap completed successfully")
        }
        #expect(ContinuousClock.now - started < .seconds(5))
        #expect(kill(pid, 0) == -1)
    }

    @Test func childReadsOnlySelectedConfiguration() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = try JSONEncoder().encode(saved)
        try bytes.write(to: url)
        let command = try MeetingCommand.Run.parse([
            "--config-file", url.path, "--model", "matrix-model", "--api-key-env", "TOCAIA_XAI_API_KEY"
        ])
        let config = try command.loadSettings()
        let credentials = try MeetingCredentials(
            saved: config.current,
            options: command.chat,
            keyEnv: command.apiKeyEnv,
            environment: ["TOCAIA_XAI_API_KEY": "matrix-chat"]
        )
        #expect(credentials.config.current.model == "matrix-model")
        #expect(credentials.chat.currentKey() == "matrix-chat")
        #expect(credentials.speech.currentKey() == "speech-stored")
        try config.update { $0.ui.language = "pt" }
        #expect(try Data(contentsOf: url) == bytes)
        try Data("invalid".utf8).write(to: url)
        #expect(throws: (any Error).self) { try command.loadSettings() }
        #expect(try Data(contentsOf: url) == Data("invalid".utf8))
    }
}
