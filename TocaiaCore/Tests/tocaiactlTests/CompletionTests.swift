import Foundation
import Testing
import TocaiaCore
@testable import tocaiactl

@Suite("CLI completion validation")
struct CompletionTests {
    private func response(_ json: String) throws -> OpenAIChatResponse {
        try JSONDecoder().decode(OpenAIChatResponse.self, from: Data(json.utf8))
    }

    @Test(arguments: [
        #"{"choices":[]}"#,
        #"{"choices":[{"message":{"role":"assistant","content":null}}]}"#,
        #"{"choices":[{"message":{"role":"assistant","content":" \n "}}]}"#,
    ])
    func missingTextFails(_ json: String) throws {
        let completion = try response(json)
        #expect(throws: CLICompletionError.empty) { try completion.requireFinalText() }
    }

    @Test func aToolRequestCannotFinishTheLastTurn() throws {
        let completion = try response("""
        {"choices":[{"message":{"role":"assistant","content":"Looking it up","tool_calls":[
            {"id":"one","function":{"name":"list_directory","arguments":"{}"}}
        ]}}]}
        """)
        #expect(throws: CLICompletionError.incomplete) { try completion.requireFinalText() }
    }

    @Test func finalTextPreservesFormatting() throws {
        let completion = try response(#"{"choices":[{"message":{"role":"assistant","content":"  OK\n"}}]}"#)
        #expect(try completion.requireFinalText() == "  OK\n")
    }
}
