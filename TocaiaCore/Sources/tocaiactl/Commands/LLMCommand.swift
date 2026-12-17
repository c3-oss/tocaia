import ArgumentParser
import Foundation
import TocaiaCore

struct LLMCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "llm",
        abstract: "Talk to an LLM provider directly (no tools).",
        subcommands: [Complete.self]
    )
}

extension LLMCommand {
    struct Complete: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "complete",
            abstract: "Single completion against any OpenAI-compatible provider."
        )

        @OptionGroup var chat: ChatOptions

        @Option(name: .long, help: "User prompt (required).")
        var prompt: String

        @Option(name: .long, help: "System prompt.")
        var system: String = "You are a helpful assistant. Be concise."

        @Option(name: .long, help: "Max tokens in the response.")
        var maxTokens: Int = 400

        func run() async throws {
            let (resolved, key) = try chat.resolve()
            CLI.stderr("provider=\(resolved.providerID.rawValue) model=\(resolved.model)")

            let client = OpenAIChatClient(baseURL: resolved.baseURL, apiKey: key)
            let body: [String: Any] = [
                "model": resolved.model,
                "max_completion_tokens": maxTokens,
                "messages": [
                    ["role": "system", "content": system],
                    ["role": "user",   "content": prompt],
                ],
            ]
            let response = try await client.chatCompletion(body: body)
            if let usage = response.usage {
                CLI.stderr("tokens: in=\(usage.prompt_tokens ?? 0) out=\(usage.completion_tokens ?? 0)")
            }
            CLI.stdout(try response.requireFinalText())
        }
    }
}
