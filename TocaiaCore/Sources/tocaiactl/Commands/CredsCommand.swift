import ArgumentParser
import Foundation
import TocaiaCore

struct CredsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "creds",
        abstract: "Manage credentials stored in ~/.tocaia/config.json (same file the GUI writes).",
        subcommands: [Get.self, Set.self, Delete.self]
    )
}

enum CredentialProvider: String, ExpressibleByArgument, CaseIterable {
    case openai
    case llm
}

private func currentKey(for provider: CredentialProvider) -> String? {
    switch provider {
    case .openai: return OpenAICredentials().currentKey()
    case .llm:    return LLMCredentials().currentKey()
    }
}

private func setKey(for provider: CredentialProvider, value: String?) throws {
    switch provider {
    case .openai: try OpenAICredentials().setKey(value)
    case .llm:    try LLMCredentials().setKey(value)
    }
}

private func mask(_ key: String) -> String {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count > 4 else { return "***" }
    let suffix = String(trimmed.suffix(4))
    return "***\(suffix) (len=\(trimmed.count))"
}

extension CredsCommand {
    struct Get: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "get",
            abstract: "Read a credential from ~/.tocaia/config.json. Output is masked unless --reveal."
        )

        @Option(name: .long, help: "Provider (openai for STT, llm for chat completions).")
        var provider: CredentialProvider

        @Flag(name: .long, help: "Print the raw key. WARNING: visible in terminal history.")
        var reveal: Bool = false

        func run() async throws {
            guard let key = currentKey(for: provider), !key.isEmpty else {
                CLI.stderr("no key stored for \(provider.rawValue)")
                throw ExitCode(2)
            }
            CLI.stdout(reveal ? key : mask(key))
        }
    }
}

extension CredsCommand {
    struct Set: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "set",
            abstract: "Store a credential in ~/.tocaia/config.json. Use --key - to read the value from stdin."
        )

        @Option(name: .long, help: "Provider (openai for STT, llm for chat completions).")
        var provider: CredentialProvider

        @Option(name: .long, help: "Key value. Pass `-` to read from stdin (one line, trailing newline stripped).")
        var key: String

        func run() async throws {
            let value: String
            if key == "-" {
                guard let line = readLine(strippingNewline: true), !line.isEmpty else {
                    throw ValidationError("--key - expected a non-empty line on stdin")
                }
                value = line
            } else {
                value = key
            }
            try setKey(for: provider, value: value)
            CLI.stderr("stored \(provider.rawValue) credential (\(mask(value)))")
        }
    }
}

extension CredsCommand {
    struct Delete: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "delete",
            abstract: "Remove a credential from ~/.tocaia/config.json."
        )

        @Option(name: .long, help: "Provider (openai for STT, llm for chat completions).")
        var provider: CredentialProvider

        func run() async throws {
            try setKey(for: provider, value: nil)
            CLI.stderr("deleted \(provider.rawValue) credential")
        }
    }
}
