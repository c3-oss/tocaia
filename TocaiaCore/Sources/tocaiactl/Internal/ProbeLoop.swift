import Foundation
import MCP
import TocaiaCore

enum ProbeLoop {
    struct Config {
        let baseURL: URL
        let apiKey: String
        let model: String
        let providerLabel: String
        let scratchDir: String
        let prompt: String
        let systemPrompt: String
        let maxIterations: Int

        static let defaultSystem = """
        You are a test agent for the Tocaia CLI. You have access to filesystem
        tools through MCP. Only read and list items inside the sandbox. Be concise.
        """
    }

    static func run(config: Config) async throws {
        CLI.stderr("provider=\(config.providerLabel) model=\(config.model)")
        CLI.stderr("scratch=\(config.scratchDir)")

        let mcpConfig = try MCPHostBootstrap.filesystemConfig(scratchDir: config.scratchDir)
        let host = try await MCPHostBootstrap.boot(
            configs: [mcpConfig],
            telemetry: StderrMCPTelemetry()
        )
        do {
            try await run(config: config, host: host)
        } catch {
            await host.shutdown()
            throw error
        }
        await host.shutdown()
    }

    private static func run(config: Config, host: any MCPHostService) async throws {
        let tools = await host.meetingTools
        CLI.stderr("mcp tools discovered: \(tools.map { $0.name }.sorted().joined(separator: ", "))")
        let bridge = MCPToolBridge(tools: tools)

        let client = OpenAIChatClient(baseURL: config.baseURL, apiKey: config.apiKey)

        var messages: [[String: Any]] = [
            ["role": "system", "content": config.systemPrompt],
            ["role": "user", "content": config.prompt],
        ]

        var totalIn = 0
        var totalOut = 0

        for iteration in 0..<config.maxIterations {
            let body: [String: Any] = [
                "model": config.model,
                "messages": messages,
                "tools": bridge.toolsPayload(),
                "tool_choice": "auto",
            ]
            CLI.stderr("[iter \(iteration)] POST chat/completions (msgs=\(messages.count))")
            let response = try await client.chatCompletion(body: body)
            if let usage = response.usage {
                totalIn += usage.prompt_tokens ?? 0
                totalOut += usage.completion_tokens ?? 0
            }
            let message = response.choices.first?.message
            let toolCalls = message?.tool_calls ?? []
            if toolCalls.isEmpty || iteration + 1 == config.maxIterations {
                let text = try response.requireFinalText()
                CLI.stdout("")
                CLI.stdout("=== final assistant message ===")
                CLI.stdout(text)
                CLI.stdout("================================")
                break
            }

            var assistantMsg: [String: Any] = ["role": "assistant"]
            if let content = message?.content { assistantMsg["content"] = content }
            assistantMsg["tool_calls"] = toolCalls.map { call -> [String: Any] in
                ["id": call.id, "type": call.type ?? "function", "function": ["name": call.function.name, "arguments": call.function.arguments]]
            }
            messages.append(assistantMsg)

            CLI.stderr("[iter \(iteration)] model requested \(toolCalls.count) tool call(s)")
            for call in toolCalls {
                try await executeAndAppend(
                    call: call,
                    bridge: bridge,
                    host: host,
                    messages: &messages
                )
            }
        }

        CLI.stderr("tokens: in=\(totalIn) out=\(totalOut)")
        let recent = await host.recentCalls
        CLI.stderr("recent MCP calls (\(recent.count)):")
        for call in recent {
            let ok = call.ok ? "ok" : "FAIL"
            CLI.stderr("  - \(call.server)/\(call.tool) [\(ok)] \(call.latencyMS)ms")
        }
    }

    private static func executeAndAppend(
        call: OpenAIToolCall,
        bridge: MCPToolBridge,
        host: any MCPHostService,
        messages: inout [[String: Any]]
    ) async throws {
        guard let route = bridge.route(wireName: call.function.name) else {
            let payload: [String: Any] = [
                "role": "tool",
                "tool_call_id": call.id,
                "content": "ERROR: unknown tool \(call.function.name)",
            ]
            messages.append(payload)
            CLI.stderr("  tool \(call.function.name): unknown — sent error back to model")
            return
        }
        CLI.stderr("  tool \(call.function.name) -> \(route.server)/\(route.tool)")

        let argsData = call.function.arguments.data(using: .utf8) ?? Data()
        var arguments: [String: Value]? = nil
        if !argsData.isEmpty {
            do {
                let decoded = try JSONDecoder().decode(Value.self, from: argsData)
                if case .object(let obj) = decoded {
                    arguments = obj
                } else {
                    arguments = ["value": decoded]
                }
            } catch {
                let payload: [String: Any] = [
                    "role": "tool",
                    "tool_call_id": call.id,
                    "content": "ERROR: failed to parse tool arguments JSON: \(error)",
                ]
                messages.append(payload)
                return
            }
        }

        let resultText: String
        let isError: Bool
        do {
            let result = try await host.callDuringMeeting(server: route.server, tool: route.tool, arguments: arguments)
            resultText = result.textContent
            isError = result.isError
        } catch {
            resultText = "ERROR: \(error)"
            isError = true
        }
        let prefix = isError ? "[error] " : ""
        let payload: [String: Any] = [
            "role": "tool",
            "tool_call_id": call.id,
            "content": prefix + resultText,
        ]
        messages.append(payload)
        CLI.stderr("  tool \(call.function.name) result (\(resultText.count) chars, error=\(isError))")
    }
}
