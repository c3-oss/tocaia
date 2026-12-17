import Foundation
import Testing
@testable import TocaiaCore

@Suite("MatrixJSONLParser")
struct MatrixJSONLParserTests {

    @Test("Parses lifecycle, transcript, suggestion, and error events")
    func parsesAllTypes() {
        let jsonl = """
        {"type":"lifecycle","lifecycle":{"kind":"listening","elapsedSeconds":0.1}}
        {"type":"transcript","transcript":{"speaker":"Ana","text":"oi","elapsedSeconds":1.5,"isFinal":true}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":9.0,"detail":"flush_requested"}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":13.5,"detail":"tool_call:github/search_issues:{\\"q\\":\\"PR 42\\"}"}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":14.1,"detail":"tool_ok:github/search_issues:230ms"}}
        {"type":"suggestion","suggestion":{"title":"PR #42","body":"c3-oss/tocaia","elapsedSeconds":17.0}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":17.0,"detail":"emit:1234in/567out"}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":17.0,"detail":"tool_iters:2"}}
        {"type":"error","error":{"phase":"audio","message":"boom","elapsedSeconds":99}}
        """
        let parsed = MatrixJSONLParser.parse(jsonl)
        #expect(parsed.lifecycle.count == 6)
        #expect(parsed.transcripts.count == 1)
        #expect(parsed.suggestions.count == 1)
        #expect(parsed.errors.count == 1)
        #expect(parsed.malformedLines == 0)
        #expect(parsed.firstSuggestion()?.title == "PR #42")
        #expect(parsed.allLifecycle(detailStartingWith: "tool_call:").count == 1)
        #expect(parsed.allLifecycle(detailStartingWith: "tool_ok:").count == 1)
        #expect(parsed.firstLifecycle(detailStartingWith: "tool_iters:")?.detail == "tool_iters:2")
        #expect(parsed.firstFinalTranscriptElapsed() == 1.5)
    }

    @Test("Malformed lines are counted but skipped")
    func malformedCounted() {
        let jsonl = """
        not json
        {"type":"lifecycle"}
        {"type":"error","lifecycle":{"kind":"listening","elapsedSeconds":0}}
        {"type":"unknown"}
        {"type":"lifecycle","lifecycle":{"kind":"listening","elapsedSeconds":0}}
        {"broken": true
        """
        let parsed = MatrixJSONLParser.parse(jsonl)
        #expect(parsed.lifecycle.count == 1)
        #expect(parsed.malformedLines == 5)
        #expect(parsed.playbackFailure != nil)
    }

    @Test("A complete run includes ordered EOF and a final transcript")
    func playbackValidation() {
        var events = MatrixJSONLEvents(lifecycle: [
            .init(kind: "listening", elapsedSeconds: 0),
            .init(kind: "audio_eof", elapsedSeconds: 1),
            .init(kind: "stopped", elapsedSeconds: 2)
        ])
        #expect(events.playbackFailure != nil)
        events.transcripts.append(.init(speaker: "Ana", text: "hi", elapsedSeconds: 0.5, isFinal: true))
        #expect(events.playbackFailure == nil)
        events.lifecycle.swapAt(1, 2)
        #expect(events.playbackFailure != nil)
    }

    @Test("Model failures surface in the verdict", arguments: ["rate_limited:60", "llm_key_missing", "empty_payload"])
    func modelFailure(_ detail: String) {
        let events = MatrixJSONLEvents(lifecycle: [.init(kind: "telemetry:llm", elapsedSeconds: 0, detail: detail)])
        #expect(MatrixMetricsExtractor.observation(from: events).errorMessage == detail)
    }

    @Test("Empty input yields zero events")
    func emptyInput() {
        let parsed = MatrixJSONLParser.parse("")
        #expect(parsed.lifecycle.isEmpty)
        #expect(parsed.transcripts.isEmpty)
        #expect(parsed.suggestions.isEmpty)
        #expect(parsed.errors.isEmpty)
        #expect(parsed.malformedLines == 0)
    }

    @Test("Metrics computed from realistic event stream")
    func metricsExtraction() {
        let jsonl = """
        {"type":"lifecycle","lifecycle":{"kind":"listening","elapsedSeconds":0.0}}
        {"type":"transcript","transcript":{"speaker":"Ana","text":"oi","elapsedSeconds":2.5,"isFinal":true}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":10.5,"detail":"flush_requested"}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":13.5,"detail":"tool_call:github/search_issues:{}"}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":14.7,"detail":"tool_ok:github/search_issues:230ms"}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":15.0,"detail":"tool_call:github/get_issue:{}"}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":15.8,"detail":"tool_ok:github/get_issue:120ms"}}
        {"type":"suggestion","suggestion":{"title":"x","body":"y","elapsedSeconds":18.0}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":18.0,"detail":"emit:300in/120out"}}
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":18.0,"detail":"tool_iters:2"}}
        """
        let parsed = MatrixJSONLParser.parse(jsonl)
        let metrics = MatrixMetricsExtractor.metrics(from: parsed)
        #expect(metrics.toolCallCount == 2)
        #expect(metrics.toolOkCount == 2)
        #expect(metrics.toolErrCount == 0)
        #expect(metrics.toolIterations == 2)
        #expect(metrics.tokensIn == 300)
        #expect(metrics.tokensOut == 120)
        #expect(metrics.debounceToFlushSec == 8.0)
        #expect(metrics.totalSec == 15.5)
    }

    @Test("observation() reflects skip and parse fail")
    func observationFlags() {
        let jsonl = """
        {"type":"lifecycle","lifecycle":{"kind":"telemetry:llm","elapsedSeconds":1,"detail":"skip:noise"}}
        """
        let parsed = MatrixJSONLParser.parse(jsonl)
        let obs = MatrixMetricsExtractor.observation(from: parsed)
        #expect(obs.skipReason == "noise")
        #expect(obs.parseFailedSnippet == nil)
        #expect(obs.emittedPayload == false)
    }
}
