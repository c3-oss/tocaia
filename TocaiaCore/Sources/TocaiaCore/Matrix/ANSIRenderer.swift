import Foundation

public struct ANSIRendererOptions: Sendable {
    public let useColor: Bool
    public let useUnicode: Bool
    public let barWidth: Int

    public init(useColor: Bool = true, useUnicode: Bool = true, barWidth: Int = 24) {
        self.useColor = useColor
        self.useUnicode = useUnicode
        self.barWidth = barWidth
    }

    public static func detect(forceNoColor: Bool = false) -> ANSIRendererOptions {
        let env = ProcessInfo.processInfo.environment
        let term = env["TERM"]?.lowercased() ?? ""
        let dumb = term == "dumb" || term.isEmpty
        let noColorEnv = env["NO_COLOR"] != nil
        let useColor = !(forceNoColor || dumb || noColorEnv)
        let useUnicode = !dumb
        return ANSIRendererOptions(useColor: useColor, useUnicode: useUnicode)
    }
}

public enum ANSIRenderer {
    public static func render(report: MatrixReport, options: ANSIRendererOptions) -> String {
        var out = ""
        out += header(report: report, options: options) + "\n\n"
        out += verdictMatrix(report: report, options: options) + "\n\n"
        out += latencyTable(report: report, options: options) + "\n\n"
        out += timeBreakdown(report: report, options: options) + "\n\n"
        out += toolsTable(report: report, options: options) + "\n\n"
        out += modelStats(report: report, options: options) + "\n"
        return out
    }

    private static func header(report: MatrixReport, options: ANSIRendererOptions) -> String {
        let formatter = ISO8601DateFormatter()
        let started = formatter.string(from: report.startedAt)
        let dur = report.finishedAt.timeIntervalSince(report.startedAt)
        let title = "Matrix: \(report.name)"
        var lines: [String] = []
        lines.append(bold(title, options: options))
        if let d = report.description {
            lines.append(dim(d, options: options))
        }
        lines.append(dim(
            "started=\(started)  duration=\(String(format: "%.1fs", dur))  cells=\(report.cells.count)  hits=\(report.aggregates.totalHits)",
            options: options
        ))
        return lines.joined(separator: "\n")
    }

    private static func verdictMatrix(report: MatrixReport, options: ANSIRendererOptions) -> String {
        let scenarios = uniqueScenarios(report)
        let models = uniqueModelLabels(report)
        var grid: [[String]] = []
        var header = ["model"]
        for s in scenarios { header.append(s) }
        grid.append(header)
        for m in models {
            var row = [m]
            for s in scenarios {
                if let cell = report.cells.first(where: { $0.modelLabel == m && $0.scenarioID == s }) {
                    row.append(verdictBadge(cell.verdict, options: options))
                } else {
                    row.append("—")
                }
            }
            grid.append(row)
        }
        return sectionTitle("Verdict matrix", options: options) + "\n" + drawTable(grid, options: options)
    }

    private static func latencyTable(report: MatrixReport, options: ANSIRendererOptions) -> String {
        var grid: [[String]] = []
        grid.append(["model", "scenario", "debounce", "flush→tool1", "roundtrip", "tool→emit", "total"])
        for cell in report.cells {
            grid.append([
                cell.modelLabel,
                cell.scenarioID,
                fmtSec(cell.metrics.debounceToFlushSec),
                fmtSec(cell.metrics.flushToFirstToolSec),
                fmtSec(cell.metrics.toolsRoundtripSec),
                fmtSec(cell.metrics.lastToolToEmitSec),
                fmtSec(cell.metrics.totalSec),
            ])
        }
        return sectionTitle("Latency breakdown", options: options) + "\n" + drawTable(grid, options: options)
    }

    private static func timeBreakdown(report: MatrixReport, options: ANSIRendererOptions) -> String {
        var lines: [String] = [sectionTitle("Where each model spends its time", options: options)]
        let models = uniqueModelLabels(report)
        for m in models {
            let modelCells = report.cells.filter { $0.modelLabel == m }
            guard !modelCells.isEmpty else { continue }
            let avgDebounce = mean(modelCells.compactMap { $0.metrics.debounceToFlushSec })
            let avgFlush = mean(modelCells.compactMap { $0.metrics.flushToFirstToolSec })
            let avgRoundtrip = mean(modelCells.compactMap { $0.metrics.toolsRoundtripSec })
            let avgEmit = mean(modelCells.compactMap { $0.metrics.lastToolToEmitSec })
            let avgTotal = mean(modelCells.compactMap { $0.metrics.totalSec })
            lines.append("")
            lines.append(bold("\(m) (avg \(String(format: "%.1fs", avgTotal ?? 0))):", options: options))
            lines.append(barLine("debounce", value: avgDebounce, total: avgTotal, options: options))
            lines.append(barLine("LLM thinking", value: avgFlush, total: avgTotal, options: options))
            lines.append(barLine("tool roundtrips", value: avgRoundtrip, total: avgTotal, options: options))
            lines.append(barLine("formatting", value: avgEmit, total: avgTotal, options: options))
        }
        return lines.joined(separator: "\n")
    }

    private static func toolsTable(report: MatrixReport, options: ANSIRendererOptions) -> String {
        var grid: [[String]] = []
        grid.append(["model", "scenario", "calls", "ok", "err", "iters"])
        for cell in report.cells {
            grid.append([
                cell.modelLabel,
                cell.scenarioID,
                String(cell.metrics.toolCallCount),
                String(cell.metrics.toolOkCount),
                String(cell.metrics.toolErrCount),
                String(cell.metrics.toolIterations),
            ])
        }
        return sectionTitle("Tool calls", options: options) + "\n" + drawTable(grid, options: options)
    }

    private static func modelStats(report: MatrixReport, options: ANSIRendererOptions) -> String {
        var grid: [[String]] = []
        grid.append(["model", "cells", "hits", "miss", "hallu", "skip", "parse_fail", "err", "none", "ungraded", "hit%", "mean_total"])
        for s in report.aggregates.perModel {
            grid.append([
                s.modelID,
                String(s.cellsTotal),
                String(s.hits),
                String(s.misses),
                String(s.hallucinations),
                String(s.skips),
                String(s.parseFails),
                String(s.errors),
                String(s.nones),
                String(s.ungraded),
                String(format: "%.0f%%", s.hitRate * 100),
                fmtSec(s.meanTotalSec),
            ])
        }
        return sectionTitle("Per-model stats", options: options) + "\n" + drawTable(grid, options: options)
    }

    private static func uniqueScenarios(_ report: MatrixReport) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for c in report.cells where seen.insert(c.scenarioID).inserted {
            out.append(c.scenarioID)
        }
        return out
    }

    private static func uniqueModelLabels(_ report: MatrixReport) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for c in report.cells where seen.insert(c.modelLabel).inserted {
            out.append(c.modelLabel)
        }
        return out
    }

    private static func verdictBadge(_ verdict: MatrixVerdict, options: ANSIRendererOptions) -> String {
        let label: String
        let color: String
        switch verdict {
        case .hit:            label = "HIT";        color = "32"
        case .miss:           label = "MISS";       color = "33"
        case .hallucination:  label = "HALLU";      color = "31"
        case .skip:           label = "SKIP";       color = "90"
        case .parseFail:      label = "PARSE_FAIL"; color = "31"
        case .error:          label = "ERROR";      color = "31"
        case .none:           label = "NONE";       color = "90"
        case .ungraded:       label = "UNGRADED";   color = "36"
        }
        guard options.useColor else { return label }
        return "\u{001B}[1;\(color)m\(label)\u{001B}[0m"
    }

    private static func fmtSec(_ value: Double?) -> String {
        guard let v = value else { return "—" }
        return String(format: "%.1fs", v)
    }

    private static func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func barLine(
        _ label: String,
        value: Double?,
        total: Double?,
        options: ANSIRendererOptions
    ) -> String {
        let valueText = fmtSec(value)
        guard let v = value, let t = total, t > 0 else {
            return String(format: "  %-20s  %s", label, valueText)
        }
        let ratio = max(0, min(1, v / t))
        let filled = Int((ratio * Double(options.barWidth)).rounded())
        let empty = options.barWidth - filled
        let fillChar = options.useUnicode ? "▰" : "#"
        let emptyChar = options.useUnicode ? "▱" : "-"
        let bar = String(repeating: fillChar, count: filled) + String(repeating: emptyChar, count: empty)
        return "  " + pad(label, width: 20) + "  " + bar + "  " + valueText
    }

    private static func sectionTitle(_ title: String, options: ANSIRendererOptions) -> String {
        bold(title, options: options)
    }

    private static func bold(_ s: String, options: ANSIRendererOptions) -> String {
        options.useColor ? "\u{001B}[1m\(s)\u{001B}[0m" : s
    }

    private static func dim(_ s: String, options: ANSIRendererOptions) -> String {
        options.useColor ? "\u{001B}[2m\(s)\u{001B}[0m" : s
    }

    private static func pad(_ s: String, width: Int) -> String {
        let raw = visibleLength(s)
        if raw >= width { return s }
        return s + String(repeating: " ", count: width - raw)
    }

    private static func visibleLength(_ s: String) -> Int {
        var inEscape = false
        var count = 0
        for ch in s {
            if ch == "\u{001B}" {
                inEscape = true
                continue
            }
            if inEscape {
                if ch == "m" { inEscape = false }
                continue
            }
            count += 1
        }
        return count
    }

    private static func drawTable(_ grid: [[String]], options: ANSIRendererOptions) -> String {
        guard !grid.isEmpty else { return "" }
        let cols = grid[0].count
        var widths = [Int](repeating: 0, count: cols)
        for row in grid {
            for (i, cell) in row.enumerated() where i < cols {
                widths[i] = max(widths[i], visibleLength(cell))
            }
        }
        let (h, v, tl, tr, bl, br, ts, bs, ls, rs, cross): (String, String, String, String, String, String, String, String, String, String, String)
        if options.useUnicode {
            (h, v, tl, tr, bl, br, ts, bs, ls, rs, cross) =
                ("─", "│", "┌", "┐", "└", "┘", "┬", "┴", "├", "┤", "┼")
        } else {
            (h, v, tl, tr, bl, br, ts, bs, ls, rs, cross) =
                ("-", "|", "+", "+", "+", "+", "+", "+", "+", "+", "+")
        }
        func hr(left: String, sep: String, right: String) -> String {
            var s = left
            for (i, w) in widths.enumerated() {
                s += String(repeating: h, count: w + 2)
                s += i == widths.count - 1 ? right : sep
            }
            return s
        }
        var lines: [String] = []
        lines.append(hr(left: tl, sep: ts, right: tr))
        for (rIdx, row) in grid.enumerated() {
            var line = v
            for (i, cell) in row.enumerated() where i < cols {
                line += " " + pad(cell, width: widths[i]) + " " + v
            }
            lines.append(line)
            if rIdx == 0 {
                lines.append(hr(left: ls, sep: cross, right: rs))
            }
        }
        lines.append(hr(left: bl, sep: bs, right: br))
        return lines.joined(separator: "\n")
    }
}
