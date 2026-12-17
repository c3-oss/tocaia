import Foundation
import os

public final class LiveDebugTelemetryStore: DebugTelemetryStore, MCPTelemetry, @unchecked Sendable {
    public let sttModel = RealtimeSessionConfig.defaultTranscriptionModel
    public var language: String { lock.withLock { sessionLanguage } }

    private let audioService: LiveAudioCaptureService
    private let credentials: OpenAICredentials

    private let lock = OSAllocatedUnfairLock()
    private var sessionLanguage = "—"
    private var lastLatencyMS: Int = 0
    private var committedAt: [String: [String: Date]] = [:]
    private var connectedSources: Set<String> = []
    private var failedSources: [String: String] = [:]
    private var mcpHostSummaryProvider: (@Sendable () -> (ready: Int, total: Int, callsLastMinute: Int))?

    private let eventsBroadcast = Broadcast<DebugEvent>()
    private let logsBroadcast = Broadcast<String>()

    public init(audioService: LiveAudioCaptureService, credentials: OpenAICredentials) {
        self.audioService = audioService
        self.credentials = credentials
    }

    public func attachMCPHostSummary(
        _ provider: @Sendable @escaping () -> (ready: Int, total: Int, callsLastMinute: Int)
    ) {
        lock.withLock { mcpHostSummaryProvider = provider }
    }

    public var sttLatencyMS: Int {
        get async { lock.withLock { lastLatencyMS } }
    }

    public var sttConnections: [DebugSTTConnection] {
        get async {
            lock.withLock {
                let names = connectedSources.union(failedSources.keys)
                return names.sorted().map { name -> DebugSTTConnection in
                    if let error = failedSources[name] {
                        return DebugSTTConnection(source: name, state: .failed, lastError: error)
                    }
                    if connectedSources.contains(name) {
                        return DebugSTTConnection(source: name, state: .connected)
                    }
                    return DebugSTTConnection(source: name, state: .idle)
                }
            }
        }
    }

    public func eventStream() -> AsyncStream<DebugEvent> {
        eventsBroadcast.subscribe(bufferingPolicy: .bufferingNewest(500))
    }
    public func logStream() -> AsyncStream<String> {
        logsBroadcast.subscribe(bufferingPolicy: .bufferingNewest(500))
    }

    public var pipelineStatus: [PipelineStageStatus] {
        get async {
            let audio = audioPipelineStatus()
            let stt = sttPipelineStatus()
            return [
                audio,
                stt,
                PipelineStageStatus(kind: .agent, health: .ok, detail: "Idle"),
                toolsPipelineStatus(),
                PipelineStageStatus(kind: .ui, health: .ok, detail: "Active"),
            ]
        }
    }

    public func beginSTTSession(language: String?) {
        lock.withLock {
            sessionLanguage = language.map(RealtimeTranscriptService.normalizeSTTLanguage) ?? "Auto"
            lastLatencyMS = 0
            committedAt.removeAll()
            connectedSources.removeAll()
            failedSources.removeAll()
        }
    }

    public func recordSTT(source: String, event: RealtimeTranscriptEvent) {
        switch event {
        case .connected:
            emit(.info, source: "STT \(source)", "WebSocket connected")
        case .ready:
            lock.withLock {
                connectedSources.insert(source)
                failedSources.removeValue(forKey: source)
            }
            emit(.info, source: "STT \(source)", "Session updated (\(sttModel))")
        case .audioCommitted(let item, let timestamp):
            lock.withLock {
                if let pending = committedAt[source], pending.count >= 128,
                   let oldest = pending.min(by: { $0.value < $1.value }) {
                    committedAt[source]?.removeValue(forKey: oldest.key)
                }
                committedAt[source, default: [:]][item] = timestamp
            }
        case .partial(let item, let text, let timestamp):
            updateLatency(source: source, item: item, at: timestamp)
            emit(.info, source: "STT \(source)", "partial len=\(text.count)")
        case .finalized(let item, let text, let timestamp):
            updateLatency(source: source, item: item, at: timestamp)
            emit(.ok, source: "STT \(source)", "final len=\(text.count)")
        case .error(let message):
            lock.withLock { failedSources[source] = message }
            emit(.error, source: "STT \(source)", message)
        case .disconnected:
            lock.withLock {
                connectedSources.remove(source)
                committedAt.removeValue(forKey: source)
            }
            emit(.warning, source: "STT \(source)", "WebSocket closed")
        }
    }

    public func recordAudioStartupErrors(_ errors: [AudioCaptureError]) {
        for error in errors {
            emit(.error, source: "Audio", "\(error)")
        }
    }

    // MARK: - MCPTelemetry

    public func recordLifecycle(server: String, event: MCPLifecycleEvent) {
        let source = "MCP \(server)"
        switch event {
        case .launched:
            emit(.info, source: source, "subprocess launched")
        case .ready(let count):
            emit(.ok, source: source, "ready (\(count) tools)")
        case .crashed(let reason):
            emit(.error, source: source, "crashed: \(Self.redact(reason))")
        case .restartScheduled(let delay):
            emit(.warning, source: source, "restart in \(String(format: "%.1f", delay))s")
        case .failed(let reason):
            emit(.error, source: source, "failed: \(Self.redact(reason))")
        case .stopped:
            emit(.info, source: source, "stopped")
        }
    }

    public func recordTool(
        server: String, tool: String,
        latencyMS: Int, ok: Bool, detail: String?
    ) {
        let source = "MCP \(server)"
        let status: DebugEventStatus = ok ? .ok : .error
        emit(status, source: source, latencyMS: latencyMS, tool)
    }

    public func recordStderr(server: String, line: String) {
        emit(.info, source: "MCP \(server) stderr", Self.redact(line))
    }

    public func recordLLM(_ message: String) {
        let status: DebugEventStatus
        if message.hasPrefix("emit") {
            status = .ok
        } else if message.hasPrefix("skip") || message.hasPrefix("flush") {
            status = .info
        } else if message.hasPrefix("rate_limited") || message.hasPrefix("http_") || message.contains("missing") {
            status = .warning
        } else if message.hasPrefix("error") || message.hasPrefix("decode") || message.hasPrefix("transport") || message.hasPrefix("invalid") || message.hasPrefix("parse_failed") {
            status = .error
        } else {
            status = .info
        }
        emit(status, source: "Agent", message)
    }

    private func audioPipelineStatus() -> PipelineStageStatus {
        let status = audioService.currentHealth
        if status.errors.count == 2 {
            return PipelineStageStatus(kind: .audio, health: .error, detail: "Mic and system unavailable")
        }
        if let error = status.errors.first {
            let name = status.microphoneError != nil ? "Mic" : "System"
            return PipelineStageStatus(kind: .audio, health: .warning, detail: "\(name): \(error)")
        }
        let detail = switch status.phase {
        case .idle: "Idle"
        case .paused: "Paused"
        case .listening: "Mic + system OK"
        case .failed: "Audio failed"
        }
        return PipelineStageStatus(kind: .audio, health: .ok, detail: detail)
    }

    private func toolsPipelineStatus() -> PipelineStageStatus {
        let provider = lock.withLock { mcpHostSummaryProvider }
        guard let provider else {
            return PipelineStageStatus(kind: .tools, health: .ok, detail: "Idle")
        }
        let (ready, total, calls) = provider()
        if total == 0 {
            return PipelineStageStatus(kind: .tools, health: .ok, detail: "No servers")
        }
        let detail = "\(ready)/\(total) servers · \(calls) calls/min"
        let health: PipelineHealth
        if ready == 0 {
            health = .error
        } else if ready < total {
            health = .warning
        } else {
            health = .ok
        }
        return PipelineStageStatus(kind: .tools, health: health, detail: detail)
    }

    private func sttPipelineStatus() -> PipelineStageStatus {
        let capture = audioService.currentHealth.phase
        if capture != .listening {
            return PipelineStageStatus(kind: .stt, health: .ok, detail: capture == .paused ? "Paused" : "Idle")
        }
        if !credentials.isConfigured {
            return PipelineStageStatus(kind: .stt, health: .error, detail: "API key not set")
        }
        let (connected, failed): (Set<String>, [String: String]) = lock.withLock {
            (connectedSources, failedSources)
        }
        if !failed.isEmpty {
            let first = failed.values.first ?? "error"
            return PipelineStageStatus(kind: .stt, health: .error, detail: first)
        }
        if connected.count >= 2 {
            let latency = lock.withLock { lastLatencyMS }
            return PipelineStageStatus(
                kind: .stt, health: .ok,
                detail: latency > 0 ? "\(latency) ms" : "connected"
            )
        }
        if connected.isEmpty {
            return PipelineStageStatus(kind: .stt, health: .warning, detail: "Connecting…")
        }
        return PipelineStageStatus(kind: .stt, health: .warning, detail: "Partial: \(connected.joined(separator: ","))")
    }

    private func updateLatency(source: String, item: String, at timestamp: Date) {
        lock.withLock {
            guard let start = committedAt[source]?.removeValue(forKey: item) else { return }
            let interval = timestamp.timeIntervalSince(start)
            guard interval.isFinite, (0...86_400).contains(interval) else { return }
            let ms = Int((interval * 1000).rounded())
            lastLatencyMS = lastLatencyMS == 0 ? ms : (lastLatencyMS * 4 + ms) / 5
        }
    }

    private func emit(_ status: DebugEventStatus, source: String, _ message: String) {
        emit(status, source: source, latencyMS: nil, message)
    }

    private func emit(_ status: DebugEventStatus, source: String, latencyMS: Int?, _ message: String) {
        let event = DebugEvent(
            timestamp: .now,
            source: source,
            message: message,
            latencyMS: latencyMS,
            status: status
        )
        eventsBroadcast.send(event)
        let stamp = ISO8601DateFormatter().string(from: event.timestamp)
        let tag = latencyMS.map { " (\($0)ms)" } ?? ""
        logsBroadcast.send("[\(stamp)] \(source): \(message)\(tag)")
    }

    private static func redact(_ line: String) -> String {
        MCPStderrRedactor.redact(line)
    }
}
