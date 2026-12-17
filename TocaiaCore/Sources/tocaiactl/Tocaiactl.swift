import ArgumentParser

@main
struct Tocaiactl: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "tocaiactl",
        abstract: "Debug & test CLI for Tocaia (exercises the same code the GUI uses).",
        version: "0.1.0",
        subcommands: [
            MCPCommand.self,
            LLMCommand.self,
            CredsCommand.self,
            FixturesCommand.self,
            ScenariosCommand.self,
            MeetingCommand.self,
            MatrixCommand.self,
        ]
    )
}
