import ArgumentParser
import Foundation
import MCP
import TocaiaCore

struct MCPCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mcp",
        abstract: "Inspect and exercise MCP servers.",
        subcommands: [Probe.self, Servers.self, Tools.self, Call.self]
    )

    static func bootConfigs() -> [MCPServerConfig] {
        MCPDefaultConfigs.bootSet() + ConfigFileStore.shared.current.mcp.customServers
    }
}

extension MCPCommand {
    struct Probe: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "probe",
            abstract: "Run an end-to-end LLM↔MCP agent loop against a filesystem sandbox."
        )

        @OptionGroup var chat: ChatOptions

        @Option(name: .long, help: "User prompt. Defaults to listing the read-only sandbox.")
        var prompt: String?

        @Option(name: .long, help: "Read-only filesystem root. Defaults to a private temporary directory.")
        var scratchDir: String?

        @Option(name: .long, help: "Hard cap on tool-use iterations.")
        var maxIter: Int?

        func run() async throws {
            let (resolved, resolvedKey) = try chat.resolve()
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("tocaia-probe-\(UUID().uuidString)")
            let scratch = scratchDir ?? temporary.path
            defer {
                if scratchDir == nil { try? FileManager.default.removeItem(at: temporary) }
            }
            let resolvedPrompt = prompt ?? defaultPrompt(scratchDir: scratch)
            let maxIterations = EnvResolver.resolveInt(
                flag: maxIter, env: EnvKey.probeMaxIter, default: 8
            )

            guard maxIterations > 0 else { throw ValidationError("--max-iter must be positive.") }

            let config = ProbeLoop.Config(
                baseURL: resolved.baseURL,
                apiKey: resolvedKey,
                model: resolved.model,
                providerLabel: resolved.providerID.rawValue,
                scratchDir: scratch,
                prompt: resolvedPrompt,
                systemPrompt: ProbeLoop.Config.defaultSystem,
                maxIterations: maxIterations
            )
            try await ProbeLoop.run(config: config)
        }

        private func defaultPrompt(scratchDir: String) -> String {
            """
            List the directory at \(scratchDir) with your read-only tools.
            Report the number of entries in one sentence.
            """
        }
    }
}

extension MCPCommand {
    struct Servers: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "servers",
            abstract: "Boot the default MCP server set and print each server's state."
        )

        func run() async throws {
            let configs = MCPCommand.bootConfigs()
            if configs.isEmpty {
                CLI.stderr("no MCP servers configured — install npx (filesystem) or mcp-ripgrep, or add an entry to ~/.tocaia/config.json mcp.custom_servers")
                return
            }
            let host = try await MCPHostBootstrap.boot(
                configs: configs, telemetry: StderrMCPTelemetry()
            )

            let transports = Dictionary(configs.map { ($0.name, $0.transportKind) }, uniquingKeysWith: { first, _ in first })

            let servers = await host.registeredServers
            await host.shutdown()
            CLI.stdout("name             transport  state       tools  last_error")
            CLI.stdout("---------------- ---------- ----------- ------ ----------")
            for s in servers {
                let stateString: String
                switch s.state {
                case .idle:                  stateString = "idle"
                case .starting:              stateString = "starting"
                case .ready:                 stateString = "ready"
                case .stopped:               stateString = "stopped"
                case .failed(let reason):    stateString = "failed(\(reason))"
                }
                let name = s.name.padding(toLength: 16, withPad: " ", startingAt: 0)
                let transport = (transports[s.name]?.rawValue ?? "?")
                    .padding(toLength: 10, withPad: " ", startingAt: 0)
                let state = stateString.padding(toLength: 11, withPad: " ", startingAt: 0)
                let tools = String(s.toolCount).padding(toLength: 6, withPad: " ", startingAt: 0)
                let err = s.lastError ?? ""
                CLI.stdout("\(name) \(transport) \(state) \(tools) \(err)")
            }
        }
    }
}

extension MCPCommand {
    struct Tools: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "tools",
            abstract: "List tools exposed by the booted MCP servers."
        )

        @Option(name: .long, help: "Only show tools from this server.")
        var server: String?

        func run() async throws {
            let configs = MCPCommand.bootConfigs()
            if configs.isEmpty {
                CLI.stderr("no MCP servers configured")
                return
            }
            let host = try await MCPHostBootstrap.boot(
                configs: configs, telemetry: StderrMCPTelemetry()
            )

            let all = await host.availableTools
            await host.shutdown()
            let filtered = server.map { name in all.filter { $0.server == name } } ?? all
            if filtered.isEmpty {
                CLI.stderr("no tools matched")
                return
            }
            CLI.stdout("server           tool")
            CLI.stdout("---------------- --------------------------------")
            for tool in filtered {
                let s = tool.server.padding(toLength: 16, withPad: " ", startingAt: 0)
                CLI.stdout("\(s) \(tool.name)")
            }
        }
    }
}

extension MCPCommand {
    struct Call: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "call",
            abstract: "Invoke a single MCP tool directly (no LLM in the loop)."
        )

        @Option(name: .long, help: "Server name (e.g. filesystem, ripgrep).")
        var server: String

        @Option(name: .long, help: "Tool name (e.g. list_directory, read_text_file).")
        var tool: String

        @Option(name: .long, help: "JSON object of arguments. Defaults to {}.")
        var args: String?

        func run() async throws {
            let configs = MCPCommand.bootConfigs()
            guard configs.contains(where: { $0.name == server }) else {
                throw ValidationError("server '\(server)' not configured (available: \(configs.map { $0.name }.joined(separator: ", ")))")
            }
            let argumentsValue: [String: Value]?
            if let args, !args.isEmpty {
                let argsData = Data(args.utf8)
                let decoded = try JSONDecoder().decode(Value.self, from: argsData)
                if case .object(let obj) = decoded {
                    argumentsValue = obj
                } else {
                    throw ValidationError("--args must be a JSON object")
                }
            } else {
                argumentsValue = nil
            }

            let host = try await MCPHostBootstrap.boot(
                configs: configs, telemetry: StderrMCPTelemetry()
            )
            let result: MCPToolResult
            do {
                result = try await host.call(server: server, tool: tool, arguments: argumentsValue)
            } catch {
                await host.shutdown()
                throw error
            }
            await host.shutdown()
            CLI.stderr("ok=\(!result.isError) latencyMS=\(result.latencyMS)")
            CLI.stdout(result.textContent)
            if result.isError { throw ExitCode.failure }
        }
    }
}
