import Foundation
import MCP

/// Minimal MCP server (2025-11-25 spec, stdio) used by TocaiaCoreTests to exercise the supervisor
/// lifecycle without depending on `npx` or any external binary.
@main
struct EchoMCP {
    static func main() async throws {
        let server = Server(
            name: "echo-mcp",
            version: "0.1.0",
            capabilities: Server.Capabilities(
                tools: Server.Capabilities.Tools(listChanged: false)
            )
        )

        await server.withMethodHandler(ListTools.self) { _ in
            if CommandLine.arguments.contains("--silent-list") {
                try await Task.sleep(for: .seconds(30))
            }
            let echoTool = Tool(
                name: "echo",
                description: "Echoes its `message` argument back as text.",
                inputSchema: .object([
                    "type": .string("object"),
                    "properties": .object([
                        "message": .object([
                            "type": .string("string"),
                            "description": .string("Text to echo back"),
                        ]),
                    ]),
                    "required": .array([.string("message")]),
                ]),
                annotations: .init(readOnlyHint: true)
            )
            return ListTools.Result(tools: [echoTool])
        }

        await server.withMethodHandler(CallTool.self) { params in
            guard params.name == "echo" else {
                return CallTool.Result(
                    content: [.text(text: "unknown tool: \(params.name)", annotations: nil, _meta: nil)],
                    isError: true
                )
            }
            let message = params.arguments?["message"]?.stringValue ?? ""
            return CallTool.Result(
                content: [.text(text: "echo: \(message)", annotations: nil, _meta: nil)],
                isError: false
            )
        }

        let transport = StdioTransport()
        try await server.start(transport: transport)
        await server.waitUntilCompleted()
    }
}
