import Foundation
import Testing
@testable import TocaiaCore

@Suite("MatrixExpectations")
struct MatrixExpectationsTests {

    @Test("Decode applies defaults for absent fields")
    func decodeDefaults() throws {
        let json = #"{}"#.data(using: .utf8)!
        let exp = try MatrixExpectationsIO.decode(json)
        #expect(exp.mustMatch.isEmpty)
        #expect(exp.mustNotMatch.isEmpty)
        #expect(exp.transcriptMustMatch.isEmpty)
        #expect(exp.minToolCalls == nil)
        #expect(exp.maxToolCalls == nil)
        #expect(exp.requireSuggestion == true)
        #expect(exp.allowSkip == false)
    }

    @Test("HIT when mustMatch matches and no mustNotMatch")
    func hitWhenMatched() throws {
        let exp = MatrixExpectations(
            mustMatch: ["PR\\s*#?42", "file source"]
        )
        let obs = MatrixObservation(
            suggestionTitle: "PR #42 — add the file source for the harness",
            suggestionBody: "c3-oss/tocaia PR #42",
            emittedPayload: true
        )
        #expect(try exp.evaluate(obs) == .hit)
    }

    @Test("MISS when mustMatch absent and no error/skip")
    func missWhenNotMatched() throws {
        let exp = MatrixExpectations(mustMatch: ["PR\\s*#?42"])
        let obs = MatrixObservation(
            suggestionTitle: "Some unrelated suggestion",
            suggestionBody: "",
            emittedPayload: true
        )
        #expect(try exp.evaluate(obs) == .miss)
    }

    @Test("HALLU when mustNotMatch matches")
    func halluWhenForbidden() throws {
        let exp = MatrixExpectations(
            mustMatch: ["#?231"],
            mustNotMatch: ["deprecated-shim.*201"]
        )
        let obs = MatrixObservation(
            suggestionTitle: "Wrong: deprecated-shim #201",
            suggestionBody: "Also #231 mentioned",
            emittedPayload: true
        )
        #expect(try exp.evaluate(obs) == .hallucination)
    }

    @Test("PARSE_FAIL beats everything else")
    func parseFailDominant() throws {
        let exp = MatrixExpectations(mustMatch: ["abc"])
        let obs = MatrixObservation(
            parseFailedSnippet: "expected {, got [",
            emittedPayload: false
        )
        #expect(try exp.evaluate(obs) == .parseFail)
    }

    @Test("ERROR beats parse_fail and skip")
    func errorDominant() throws {
        let exp = MatrixExpectations()
        let obs = MatrixObservation(
            parseFailedSnippet: "bad",
            errorMessage: "http_401"
        )
        #expect(try exp.evaluate(obs) == .error)
    }

    @Test("SKIP when skip allowed")
    func skipWhenAllowed() throws {
        let exp = MatrixExpectations(allowSkip: true)
        let obs = MatrixObservation(skipReason: "noise")
        #expect(try exp.evaluate(obs) == .skip)
    }

    @Test("MISS when skip not allowed")
    func skipBecomesMiss() throws {
        let exp = MatrixExpectations(allowSkip: false)
        let obs = MatrixObservation(skipReason: "noise")
        #expect(try exp.evaluate(obs) == .miss)
    }

    @Test("Missing payload satisfies only optional expectations without required matches or tool calls")
    func missingPayload() throws {
        let obs = MatrixObservation()
        #expect(try MatrixExpectations().evaluate(obs) == .miss)
        #expect(try MatrixExpectations(requireSuggestion: false).evaluate(obs) == .none)
        #expect(try MatrixExpectations(mustMatch: ["x"], requireSuggestion: false).evaluate(obs) == .miss)
        #expect(try MatrixExpectations(minToolCalls: 1, requireSuggestion: false).evaluate(obs) == .miss)
    }

    @Test("Invalid expectations fail before a paid run", arguments: [
        #"{"mustMatch":"x"}"#, #"{"mustNotMatch":["["]}"#, #"{"minToolCalls":-1}"#,
        #"{"transcriptMustMatch":["("]}"#, #"{"transcriptMustMatch":"x"}"#,
        #"{"minToolCalls":2,"maxToolCalls":1}"#, #"{"allowSkip":"true"}"#, #"{"mustMacth":["x"]}"#
    ])
    func invalidSidecar(_ json: String) {
        #expect(throws: MatrixExpectationsError.self) {
            _ = try MatrixExpectationsIO.decode(Data(json.utf8))
        }
    }

    @Test("A failed subprocess or missing event log cannot pass", arguments: ["/usr/bin/false", "/usr/bin/true"])
    func failedCell(_ executable: String) throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let config = tmp.appendingPathComponent("config.json")
        let sidecar = tmp.appendingPathComponent("check.expectations.json")
        try Data("{}".utf8).write(to: config)
        try Data().write(to: tmp.appendingPathComponent("check.wav"))
        let runner = MatrixRunner(
            config: MatrixConfig(
                name: "test",
                models: [.init(id: "test", providerID: "openai", baseURL: "https://api.openai.com/v1")],
                scenarios: [.init(id: "check")]
            ),
            options: .init(executablePath: executable, fixturesDir: tmp, outputDir: tmp, configFileURL: config)
        )
        let report = try runner.run()
        let cell = try #require(report.cells.first)
        #expect(cell.verdict == .error)
        #expect(cell.errorMessage != nil)
        #expect(cell.exitCode == (executable == "/usr/bin/false" ? 1 : 0))
        try Data(#"{"mustMatch":["("]}"#.utf8).write(to: sidecar)
        #expect(throws: MatrixRunnerError.self) { _ = try runner.run() }
    }

    @Test("Tool count below min => MISS")
    func belowMinToolCalls() throws {
        let exp = MatrixExpectations(mustMatch: ["x"], minToolCalls: 2)
        let obs = MatrixObservation(
            suggestionTitle: "x",
            toolCallCount: 1,
            emittedPayload: true
        )
        #expect(try exp.evaluate(obs) == .miss)
    }

    @Test("Tool count above max => MISS")
    func aboveMaxToolCalls() throws {
        let exp = MatrixExpectations(mustMatch: ["x"], maxToolCalls: 3)
        let obs = MatrixObservation(
            suggestionTitle: "x",
            toolCallCount: 99,
            emittedPayload: true
        )
        #expect(try exp.evaluate(obs) == .miss)
    }

    @Test("Empty mustMatch yields HIT when payload exists")
    func emptyMustMatchPassesOnEmit() throws {
        let exp = MatrixExpectations()
        let obs = MatrixObservation(
            suggestionTitle: "any title",
            emittedPayload: true
        )
        #expect(try exp.evaluate(obs) == .hit)
    }

    @Test("Sidecar load returns nil for missing file")
    func sidecarMissing() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("matrix-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let loaded = try MatrixExpectationsIO.load(scenarioID: "nope", fixturesDir: tmp)
        #expect(loaded == nil)
    }

    @Test("Sidecar load throws on a malformed file (distinct from missing)")
    func sidecarMalformedThrows() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("matrix-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let path = tmp.appendingPathComponent("scenarioA.expectations.json")
        try "{ not valid json ".write(to: path, atomically: true, encoding: .utf8)
        #expect(throws: (any Error).self) {
            _ = try MatrixExpectationsIO.load(scenarioID: "scenarioA", fixturesDir: tmp)
        }
    }

    @Test("Sidecar load reads existing file")
    func sidecarLoad() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("matrix-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let path = tmp.appendingPathComponent("scenarioA.expectations.json")
        let json = #"{"mustMatch":["PR\\s*#?18"],"requireSuggestion":true}"#
        try json.write(to: path, atomically: true, encoding: .utf8)
        let loaded = try MatrixExpectationsIO.load(scenarioID: "scenarioA", fixturesDir: tmp)
        #expect(loaded?.mustMatch == ["PR\\s*#?18"])
    }
}
