import Foundation

public struct MatrixCellMetrics: Sendable, Codable, Equatable {
    public let toolCallCount: Int
    public let toolOkCount: Int
    public let toolErrCount: Int
    public let toolIterations: Int

    public let debounceToFlushSec: Double?
    public let flushToFirstToolSec: Double?
    public let toolsRoundtripSec: Double?
    public let lastToolToEmitSec: Double?
    public let totalSec: Double?

    public let tokensIn: Int?
    public let tokensOut: Int?

    public init(
        toolCallCount: Int = 0,
        toolOkCount: Int = 0,
        toolErrCount: Int = 0,
        toolIterations: Int = 0,
        debounceToFlushSec: Double? = nil,
        flushToFirstToolSec: Double? = nil,
        toolsRoundtripSec: Double? = nil,
        lastToolToEmitSec: Double? = nil,
        totalSec: Double? = nil,
        tokensIn: Int? = nil,
        tokensOut: Int? = nil
    ) {
        self.toolCallCount = toolCallCount
        self.toolOkCount = toolOkCount
        self.toolErrCount = toolErrCount
        self.toolIterations = toolIterations
        self.debounceToFlushSec = debounceToFlushSec
        self.flushToFirstToolSec = flushToFirstToolSec
        self.toolsRoundtripSec = toolsRoundtripSec
        self.lastToolToEmitSec = lastToolToEmitSec
        self.totalSec = totalSec
        self.tokensIn = tokensIn
        self.tokensOut = tokensOut
    }
}

public enum MatrixMetricsExtractor {
    public static func metrics(from events: MatrixJSONLEvents) -> MatrixCellMetrics {
        let toolCalls = events.allLifecycle(detailStartingWith: "tool_call:")
        let toolOks = events.allLifecycle(detailStartingWith: "tool_ok:")
        let toolErrs = events.allLifecycle(detailStartingWith: "tool_err:")

        var iterations = 0
        if let it = events.firstLifecycle(detailStartingWith: "tool_iters:"),
           let raw = it.detail?.split(separator: ":").last,
           let n = Int(raw) {
            iterations = n
        }

        let firstFinalTranscript = events.firstFinalTranscriptElapsed()
        let flushElapsed = events.firstLifecycle(detailStartingWith: "flush_requested")?.elapsedSeconds
        let firstToolCallElapsed = toolCalls.first?.elapsedSeconds
        let lastToolFinishElapsed = toolOks.last?.elapsedSeconds ?? toolErrs.last?.elapsedSeconds
        let firstSuggestionElapsed = events.firstSuggestion()?.elapsedSeconds

        let debounceToFlush: Double?
        if let final = firstFinalTranscript, let flush = flushElapsed, flush >= final {
            debounceToFlush = flush - final
        } else { debounceToFlush = nil }

        let flushToFirstTool: Double?
        if let flush = flushElapsed, let firstTool = firstToolCallElapsed, firstTool >= flush {
            flushToFirstTool = firstTool - flush
        } else { flushToFirstTool = nil }

        let toolsRoundtrip: Double?
        if let firstTool = firstToolCallElapsed, let lastFinish = lastToolFinishElapsed, lastFinish >= firstTool {
            toolsRoundtrip = lastFinish - firstTool
        } else { toolsRoundtrip = nil }

        let lastToolToEmit: Double?
        if let lastFinish = lastToolFinishElapsed, let emit = firstSuggestionElapsed, emit >= lastFinish {
            lastToolToEmit = emit - lastFinish
        } else if let flush = flushElapsed, let emit = firstSuggestionElapsed, emit >= flush {
            lastToolToEmit = emit - flush
        } else { lastToolToEmit = nil }

        let total: Double?
        if let final = firstFinalTranscript, let emit = firstSuggestionElapsed, emit >= final {
            total = emit - final
        } else { total = nil }

        var promptTokens: Int? = nil
        var completionTokens: Int? = nil
        if let emit = events.firstLifecycle(detailStartingWith: "emit:"),
           let detail = emit.detail {
            let suffix = detail.dropFirst("emit:".count)
            let parts = suffix.split(separator: "/")
            if parts.count == 2 {
                let inPart = parts[0]
                let outPart = parts[1]
                let inDigits = inPart.prefix { $0.isNumber }
                let outDigits = outPart.prefix { $0.isNumber }
                promptTokens = Int(inDigits)
                completionTokens = Int(outDigits)
            }
        }

        return MatrixCellMetrics(
            toolCallCount: toolCalls.count,
            toolOkCount: toolOks.count,
            toolErrCount: toolErrs.count,
            toolIterations: iterations,
            debounceToFlushSec: debounceToFlush,
            flushToFirstToolSec: flushToFirstTool,
            toolsRoundtripSec: toolsRoundtrip,
            lastToolToEmitSec: lastToolToEmit,
            totalSec: total,
            tokensIn: promptTokens,
            tokensOut: completionTokens
        )
    }

    public static func observation(from events: MatrixJSONLEvents) -> MatrixObservation {
        let suggestion = events.firstSuggestion()
        var skipReason: String?
        var parseFailDetail: String?
        var firstError = events.errors.first?.message
        var diagnostics = [String]()
        for (index, event) in events.lifecycle.enumerated() {
            guard let detail = event.detail else { continue }
            if event.kind == "telemetry:llm", events.isAfterFirstCard(lifecycleIndex: index) {
                if MeetingEvent.isFailureTelemetry(detail) || detail.hasPrefix("parse_failed") {
                    diagnostics.append(detail)
                }
                continue
            }
            if MeetingEvent.isFailureTelemetry(detail) {
                firstError = firstError ?? detail
            } else if detail.hasPrefix("parse_failed") {
                parseFailDetail = parseFailDetail ?? detail
            } else if detail.hasPrefix("skip:") && suggestion == nil && skipReason == nil {
                skipReason = String(detail.dropFirst("skip:".count))
            }
        }
        let toolCalls = events.allLifecycle(detailStartingWith: "tool_call:")
        let toolOks = events.allLifecycle(detailStartingWith: "tool_ok:")
        let toolErrs = events.allLifecycle(detailStartingWith: "tool_err:")

        return MatrixObservation(
            suggestionTitle: suggestion?.title,
            suggestionBody: suggestion?.body,
            suggestionReason: suggestion?.reason,
            toolCallCount: toolCalls.count,
            toolOkCount: toolOks.count,
            toolErrCount: toolErrs.count,
            skipReason: skipReason,
            parseFailedSnippet: parseFailDetail,
            emittedPayload: suggestion != nil,
            errorMessage: firstError,
            finalTranscript: events.finalTranscript,
            diagnostics: diagnostics
        )
    }
}
