import Foundation
import Testing
@testable import TocaiaCore

@Suite("Matrix grading")
struct MatrixGradingTests {
    private func grade(
        _ events: [MeetingEvent],
        expectations: MatrixExpectations? = MatrixExpectations(mustMatch: ["320 ms"]),
        exitCode: Int32 = 0
    ) throws -> MatrixCell {
        let stream: [MeetingEvent] = [
            .lifecycle(.init(kind: "listening", elapsedSeconds: 0))
        ] + events + [
            .lifecycle(.init(kind: "audio_eof", elapsedSeconds: 4)),
            .lifecycle(.init(kind: "stopped", elapsedSeconds: 5))
        ]
        let result = MatrixCellRunResult(
            events: MatrixJSONLParser.parse(stream.map(\.jsonl).joined(separator: "\n")),
            exitCode: exitCode,
            wallClockSec: 5,
            stderrTail: "",
            eventsLogPath: URL(fileURLWithPath: "/tmp/example.jsonl")
        )
        return try MatrixRunner.makeCell(
            model: .init(id: "test", providerID: "custom", baseURL: "https://example.invalid"),
            scenarioID: "test", result: result, expectations: expectations
        )
    }

    private func speech(_ text: String, final: Bool = true) -> MeetingEvent {
        .transcript(.init(speaker: "Ana", text: text, elapsedSeconds: 1, isFinal: final))
    }

    private func llm(_ detail: String) -> MeetingEvent {
        .lifecycle(.init(kind: "telemetry:llm", elapsedSeconds: 2, detail: detail))
    }

    private let card = MeetingEvent.suggestion(.init(title: "Latency", body: "320 ms", elapsedSeconds: 2))

    @Test("Later model failures are diagnostic and preserve the first card verdict")
    func laterFailures() throws {
        let events = [speech("Question"), card, llm("rate_limited:30"), llm("parse_failed"), llm("skip:model")]
        let hit = try grade(events)
        #expect(hit.verdict == .hit)
        #expect(hit.diagnostics == ["rate_limited:30", "parse_failed"])
        #expect(hit.errorMessage == nil)
        #expect(hit.parseFailSnippet == nil)
        #expect(try grade(events, expectations: .init(mustMatch: ["400 ms"])).verdict == .miss)
        #expect(try grade(events, expectations: nil).verdict == .ungraded)
        let data = try JSONEncoder().encode(hit)
        #expect(try JSONDecoder().decode(MatrixCell.self, from: data) == hit)
    }

    @Test("Model failures before the first card and runtime failures remain fatal")
    func earlierAndRuntimeFailures() throws {
        let question = speech("Question")
        #expect(try grade([question, llm("http_401"), card]).verdict == .error)
        #expect(try grade([question, llm("parse_failed"), card]).verdict == .parseFail)
        #expect(try grade([question, card], exitCode: 1).verdict == .error)
        let error = MeetingEvent.error(.init(phase: "audio", message: "failed", elapsedSeconds: 3))
        #expect(try grade([question, card, error]).verdict == .error)
        #expect(try grade([question, card, speech("unfinished", final: false)]).verdict == .error)
    }

    @Test("Recall requires the spoken limit and the final question independently of the card")
    func recallFixture() throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../matrices/meeting-recall").standardizedFileURL
        let expected = try #require(try MatrixExpectationsIO.load(scenarioID: "latency-pt-br", fixturesDir: directory))
        let script = try MeetingScriptIO.decode(Data(contentsOf: directory.appendingPathComponent("latency-pt-br.json")))
        let whole = speech(script.turns.map(\.text).joined(separator: " "))
        #expect(try grade([whole, card], expectations: expected).verdict == .hit)

        let limit = speech("A equipe aprovou 320 milissegundos.")
        let question = speech("QUAL FOI O LIMITE de latência aprovado para a busca?")
        let missing = try grade([limit, card], expectations: expected)
        #expect(missing.verdict == .error)
        #expect(missing.errorMessage?.contains("transcriptMustMatch[1]") == true)
        #expect(try grade([speech("320 ms", final: false), question, card], expectations: expected).verdict == .error)
        #expect(try grade([limit, question, card], expectations: expected).verdict == .hit)
        #expect(try grade([limit, question], expectations: expected).verdict == .miss)
    }
}
