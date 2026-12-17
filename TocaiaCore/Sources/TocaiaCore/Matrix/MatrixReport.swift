import Foundation

public struct MatrixCell: Sendable, Codable, Equatable {
    public let modelID: String
    public let modelLabel: String
    public let scenarioID: String
    public let verdict: MatrixVerdict
    public let metrics: MatrixCellMetrics
    public let suggestionTitle: String?
    public let suggestionBody: String?
    public let suggestionReason: String?
    public let errorMessage: String?
    public let diagnostics: [String]?
    public let skipReason: String?
    public let parseFailSnippet: String?
    public let exitCode: Int32
    public let wallClockSec: Double
    public let eventsLogPath: String

    public init(
        modelID: String,
        modelLabel: String,
        scenarioID: String,
        verdict: MatrixVerdict,
        metrics: MatrixCellMetrics,
        suggestionTitle: String? = nil,
        suggestionBody: String? = nil,
        suggestionReason: String? = nil,
        errorMessage: String? = nil,
        diagnostics: [String]? = nil,
        skipReason: String? = nil,
        parseFailSnippet: String? = nil,
        exitCode: Int32 = 0,
        wallClockSec: Double = 0,
        eventsLogPath: String = ""
    ) {
        self.modelID = modelID
        self.modelLabel = modelLabel
        self.scenarioID = scenarioID
        self.verdict = verdict
        self.metrics = metrics
        self.suggestionTitle = suggestionTitle
        self.suggestionBody = suggestionBody
        self.suggestionReason = suggestionReason
        self.errorMessage = errorMessage
        self.diagnostics = diagnostics
        self.skipReason = skipReason
        self.parseFailSnippet = parseFailSnippet
        self.exitCode = exitCode
        self.wallClockSec = wallClockSec
        self.eventsLogPath = eventsLogPath
    }
}

public struct MatrixModelStats: Sendable, Codable, Equatable {
    public let modelID: String
    public let cellsTotal: Int
    public let hits: Int
    public let misses: Int
    public let hallucinations: Int
    public let skips: Int
    public let parseFails: Int
    public let errors: Int
    public let nones: Int
    public let ungraded: Int
    public let meanTotalSec: Double?
    public let meanToolCalls: Double?

    public init(
        modelID: String,
        cellsTotal: Int = 0,
        hits: Int = 0,
        misses: Int = 0,
        hallucinations: Int = 0,
        skips: Int = 0,
        parseFails: Int = 0,
        errors: Int = 0,
        nones: Int = 0,
        ungraded: Int = 0,
        meanTotalSec: Double? = nil,
        meanToolCalls: Double? = nil
    ) {
        self.modelID = modelID
        self.cellsTotal = cellsTotal
        self.hits = hits
        self.misses = misses
        self.hallucinations = hallucinations
        self.skips = skips
        self.parseFails = parseFails
        self.errors = errors
        self.nones = nones
        self.ungraded = ungraded
        self.meanTotalSec = meanTotalSec
        self.meanToolCalls = meanToolCalls
    }

    public var hitRate: Double {
        cellsTotal > 0 ? Double(hits) / Double(cellsTotal) : 0
    }
}

public struct MatrixAggregates: Sendable, Codable, Equatable {
    public let perModel: [MatrixModelStats]
    public let totalCells: Int
    public let totalHits: Int

    public init(perModel: [MatrixModelStats] = [], totalCells: Int = 0, totalHits: Int = 0) {
        self.perModel = perModel
        self.totalCells = totalCells
        self.totalHits = totalHits
    }
}

public struct MatrixReport: Sendable, Codable, Equatable {
    public let name: String
    public let description: String?
    public let startedAt: Date
    public let finishedAt: Date
    public let configHash: String
    public let cells: [MatrixCell]
    public let aggregates: MatrixAggregates

    public init(
        name: String,
        description: String?,
        startedAt: Date,
        finishedAt: Date,
        configHash: String,
        cells: [MatrixCell],
        aggregates: MatrixAggregates
    ) {
        self.name = name
        self.description = description
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.configHash = configHash
        self.cells = cells
        self.aggregates = aggregates
    }
}

public enum MatrixReportIO {
    public static func encode(_ report: MatrixReport) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(report)
    }

    public static func decode(_ data: Data) throws -> MatrixReport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MatrixReport.self, from: data)
    }

    public static func load(from url: URL) throws -> MatrixReport {
        let data = try Data(contentsOf: url)
        return try decode(data)
    }
}

extension MatrixAggregates {
    public static func compute(cells: [MatrixCell]) -> MatrixAggregates {
        var byModel: [String: [MatrixCell]] = [:]
        for c in cells {
            byModel[c.modelID, default: []].append(c)
        }
        var stats: [MatrixModelStats] = []
        for (modelID, modelCells) in byModel.sorted(by: { $0.key < $1.key }) {
            var hits = 0, misses = 0, halls = 0, skips = 0, parseFails = 0, errs = 0, nones = 0, ung = 0
            var totalSecs: [Double] = []
            var toolCounts: [Int] = []
            for c in modelCells {
                switch c.verdict {
                case .hit: hits += 1
                case .miss: misses += 1
                case .hallucination: halls += 1
                case .skip: skips += 1
                case .parseFail: parseFails += 1
                case .error: errs += 1
                case .none: nones += 1
                case .ungraded: ung += 1
                }
                if let t = c.metrics.totalSec { totalSecs.append(t) }
                toolCounts.append(c.metrics.toolCallCount)
            }
            let meanTotal: Double? = totalSecs.isEmpty
                ? nil
                : totalSecs.reduce(0, +) / Double(totalSecs.count)
            let meanTools: Double? = toolCounts.isEmpty
                ? nil
                : Double(toolCounts.reduce(0, +)) / Double(toolCounts.count)
            stats.append(MatrixModelStats(
                modelID: modelID,
                cellsTotal: modelCells.count,
                hits: hits,
                misses: misses,
                hallucinations: halls,
                skips: skips,
                parseFails: parseFails,
                errors: errs,
                nones: nones,
                ungraded: ung,
                meanTotalSec: meanTotal,
                meanToolCalls: meanTools
            ))
        }
        let totalHits = stats.reduce(0) { $0 + $1.hits }
        return MatrixAggregates(perModel: stats, totalCells: cells.count, totalHits: totalHits)
    }
}
