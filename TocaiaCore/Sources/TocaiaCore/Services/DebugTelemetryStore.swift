import Foundation

public protocol DebugTelemetryStore: AnyObject, Sendable {
    var pipelineStatus: [PipelineStageStatus] { get async }
    func eventStream() -> AsyncStream<DebugEvent>
    func logStream() -> AsyncStream<String>
    var sttModel: String { get }
    var language: String { get }
    var sttLatencyMS: Int { get async }
    var sttConnections: [DebugSTTConnection] { get async }
}

public final class StubDebugTelemetryStore: DebugTelemetryStore, @unchecked Sendable {
    public init() {}

    public let sttModel = RealtimeSessionConfig.defaultTranscriptionModel
    public let language = "pt-BR / en"

    public var sttLatencyMS: Int { get async { 420 } }

    public var sttConnections: [DebugSTTConnection] {
        get async {
            [
                DebugSTTConnection(source: "mic", state: .connected),
                DebugSTTConnection(source: "system", state: .connected),
            ]
        }
    }

    public var pipelineStatus: [PipelineStageStatus] {
        get async { MockData.pipelineStatuses }
    }

    public func eventStream() -> AsyncStream<DebugEvent> {
        AsyncStream { continuation in
            let task = Task {
                let templates = MockData.debugEvents
                var index = 0
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 4_500_000_000)
                    let template = templates[index % templates.count]
                    let event = DebugEvent(
                        timestamp: Date(),
                        source: template.source,
                        message: template.message,
                        latencyMS: template.latencyMS,
                        status: template.status
                    )
                    continuation.yield(event)
                    index += 1
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func logStream() -> AsyncStream<String> {
        AsyncStream { continuation in
            let task = Task {
                let templates = MockData.debugLogs
                var index = 0
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    continuation.yield(templates[index % templates.count])
                    index += 1
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
