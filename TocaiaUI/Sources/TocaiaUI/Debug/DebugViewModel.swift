import Foundation
import Observation
import TocaiaCore

@MainActor
@Observable
public final class DebugViewModel {
    public var statuses: [PipelineStageStatus] = []
    public var events: [DebugEvent] = []
    public var logs: [String] = []
    public var micLevel: Double = 0
    public var systemLevel: Double = 0

    private var eventsTask: Task<Void, Never>?
    private var logsTask: Task<Void, Never>?
    private var audioTask: Task<Void, Never>?
    private var pipelineRefreshTask: Task<Void, Never>?

    public init() {}

    public func start(
        telemetry: any DebugTelemetryStore,
        audio: any AudioCaptureService
    ) {
        stop()

        pipelineRefreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.statuses = await telemetry.pipelineStatus
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }

        eventsTask = Task { @MainActor [weak self] in
            for await event in telemetry.eventStream() {
                guard let self else { return }
                self.events.insert(event, at: 0)
                if self.events.count > 50 {
                    self.events.removeLast(self.events.count - 50)
                }
            }
        }

        logsTask = Task { @MainActor [weak self] in
            for await line in telemetry.logStream() {
                guard let self else { return }
                self.logs.append(line)
                if self.logs.count > 200 {
                    self.logs.removeFirst(self.logs.count - 200)
                }
            }
        }

        audioTask = Task { @MainActor [weak self] in
            for await level in audio.levels() {
                guard let self else { return }
                switch level.source {
                case .microphone: self.micLevel = Double(level.value)
                case .system:     self.systemLevel = Double(level.value)
                }
            }
        }
    }

    public func stop() {
        eventsTask?.cancel();           eventsTask = nil
        logsTask?.cancel();             logsTask = nil
        audioTask?.cancel();            audioTask = nil
        pipelineRefreshTask?.cancel();  pipelineRefreshTask = nil
    }

    public func clear() {
        events.removeAll()
        logs.removeAll()
    }
}
