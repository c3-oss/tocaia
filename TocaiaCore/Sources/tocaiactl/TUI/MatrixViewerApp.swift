import Foundation
import SwiftTUI
import TocaiaCore

struct MatrixViewerApp: View {
    let report: MatrixReport

    @State private var selectedIndex: Int = 0

    var body: some View {
        VStack(alignment: .leading) {
            Text("Matrix: \(report.name)").bold()
            if let desc = report.description {
                Text(desc).foregroundColor(.gray)
            }
            Text(
                "cells=\(report.cells.count)  hits=\(report.aggregates.totalHits)  duration=\(durationSummary())"
            )
            .foregroundColor(.gray)

            Divider()

            HStack(alignment: .top) {
                cellList
                Divider()
                detailPane
            }
        }
        .padding(1)
    }

    private var cellList: some View {
        VStack(alignment: .leading) {
            Text("Cells").bold()
            ScrollView {
                VStack(alignment: .leading) {
                    ForEach(0..<report.cells.count, id: \.self) { idx in
                        cellButton(idx: idx)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func cellButton(idx: Int) -> some View {
        let cell = report.cells[idx]
        let prefix = idx == selectedIndex ? "▸ " : "  "
        Button(action: { selectedIndex = idx }) {
            HStack {
                Text("\(prefix)\(cell.modelLabel) × \(cell.scenarioID)")
                Spacer()
                Text(verdictBadge(cell.verdict))
                    .foregroundColor(verdictColor(cell.verdict))
            }
        }
    }

    private var detailPane: some View {
        VStack(alignment: .leading) {
            if report.cells.indices.contains(selectedIndex) {
                cellDetail(cell: report.cells[selectedIndex])
            } else {
                Text("(no cells)")
            }
        }
    }

    private func cellDetail(cell: MatrixCell) -> some View {
        VStack(alignment: .leading) {
            cellHeader(cell: cell)
            Divider()
            metricsBlock(cell.metrics)
            Divider()
            suggestionBlock(cell: cell)
            issuesBlock(cell: cell)
            Text("events: \(cell.eventsLogPath)").foregroundColor(.gray)
        }
    }

    @ViewBuilder
    private func cellHeader(cell: MatrixCell) -> some View {
        Text("Verdict: \(verdictBadge(cell.verdict))")
            .foregroundColor(verdictColor(cell.verdict))
            .bold()
        Text("Model: \(cell.modelLabel)").foregroundColor(.gray)
        Text("Scenario: \(cell.scenarioID)").foregroundColor(.gray)
    }

    @ViewBuilder
    private func suggestionBlock(cell: MatrixCell) -> some View {
        if let title = cell.suggestionTitle, !title.isEmpty {
            Text("Suggestion").bold()
            Text(title).foregroundColor(.cyan)
            if let body = cell.suggestionBody, !body.isEmpty {
                Text(body)
            }
            if let reason = cell.suggestionReason, !reason.isEmpty {
                Text("(reason: \(reason))").foregroundColor(.gray)
            }
        }
    }

    @ViewBuilder
    private func issuesBlock(cell: MatrixCell) -> some View {
        if let err = cell.errorMessage, !err.isEmpty {
            Text("Error").bold().foregroundColor(.red)
            Text(err)
        }
        if let skip = cell.skipReason, !skip.isEmpty {
            Text("Skip reason").bold().foregroundColor(.yellow)
            Text(skip)
        }
        if let pf = cell.parseFailSnippet, !pf.isEmpty {
            Text("Parse failed").bold().foregroundColor(.red)
            Text(pf)
        }
    }

    private func metricsBlock(_ m: MatrixCellMetrics) -> some View {
        VStack(alignment: .leading) {
            Text("Latency").bold()
            Text("  debounce      \(fmtSec(m.debounceToFlushSec))")
            Text("  flush→tool1   \(fmtSec(m.flushToFirstToolSec))")
            Text("  roundtrip     \(fmtSec(m.toolsRoundtripSec))")
            Text("  tool→emit     \(fmtSec(m.lastToolToEmitSec))")
            Text("  total         \(fmtSec(m.totalSec))").bold()
            Text("Tools").bold()
            Text("  calls=\(m.toolCallCount)  ok=\(m.toolOkCount)  err=\(m.toolErrCount)  iters=\(m.toolIterations)")
            if let tIn = m.tokensIn, let tOut = m.tokensOut {
                Text("Tokens").bold()
                Text("  in=\(tIn)  out=\(tOut)")
            }
        }
    }

    private func durationSummary() -> String {
        let dur = report.finishedAt.timeIntervalSince(report.startedAt)
        return String(format: "%.1fs", dur)
    }

    private func fmtSec(_ value: Double?) -> String {
        guard let v = value else { return "—" }
        return String(format: "%.2fs", v)
    }

    private func verdictBadge(_ v: MatrixVerdict) -> String {
        switch v {
        case .hit:            return "HIT"
        case .miss:           return "MISS"
        case .hallucination:  return "HALLU"
        case .skip:           return "SKIP"
        case .parseFail:      return "PARSE_FAIL"
        case .error:          return "ERROR"
        case .none:           return "NONE"
        case .ungraded:       return "UNGRADED"
        }
    }

    private func verdictColor(_ v: MatrixVerdict) -> SwiftTUI.Color {
        switch v {
        case .hit:            return .green
        case .miss:           return .yellow
        case .hallucination:  return .red
        case .skip:           return .gray
        case .parseFail:      return .red
        case .error:          return .red
        case .none:           return .gray
        case .ungraded:       return .cyan
        }
    }
}
