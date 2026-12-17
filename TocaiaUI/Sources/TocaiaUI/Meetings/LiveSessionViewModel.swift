import Foundation
import Observation
import TocaiaCore

@MainActor
@Observable
public final class LiveSessionViewModel {
    public var sources: [AudioSource] = []
    public var micLevel: Double = 0
    public var systemLevel: Double = 0
    public var segments: [TranscriptSegment] = []
    public var sttModel: String = ""
    public var sttLanguage: String = ""
    public var sttLatencyMS: Int = 0

    private var audioTask: Task<Void, Never>?
    private var transcriptTask: Task<Void, Never>?
    private static let segmentLimit = 200

    public init() {}

    public func start(
        audio: any AudioCaptureService,
        transcript: any TranscriptService,
        telemetry: any DebugTelemetryStore,
        isActive: Bool = true
    ) {
        stop()
        sttModel = telemetry.sttModel
        sttLanguage = telemetry.language

        audioTask = Task { [weak self] in
            let sources = await audio.sources
            let latency = await telemetry.sttLatencyMS
            guard !Task.isCancelled else { return }
            self?.sources = sources
            self?.sttLatencyMS = latency
            guard isActive else { return }
            for await level in audio.levels() {
                guard let self, !Task.isCancelled else { return }
                switch level.source {
                case .microphone: micLevel = Double(level.value)
                case .system: systemLevel = Double(level.value)
                }
            }
        }

        guard isActive else { return }
        let updates = transcript.stream()
        transcriptTask = Task { [weak self] in
            let backlog = await transcript.backlog
            guard !Task.isCancelled else { return }
            self?.segments = Array(backlog.suffix(Self.segmentLimit))
            for await segment in updates {
                guard let self, !Task.isCancelled else { return }
                if segment.isFinal {
                    let latency = await telemetry.sttLatencyMS
                    guard !Task.isCancelled else { return }
                    sttLatencyMS = latency
                    sttLanguage = telemetry.language
                }
                if let idx = segments.lastIndex(where: { $0.id == segment.id }) {
                    if !segments[idx].isFinal || segment.isFinal { segments[idx] = segment }
                } else {
                    segments.append(segment)
                    if segments.count > Self.segmentLimit { segments.removeFirst() }
                }
            }
        }
    }

    public func stop() {
        audioTask?.cancel()
        audioTask = nil
        transcriptTask?.cancel()
        transcriptTask = nil
        segments = []
        micLevel = 0
        systemLevel = 0
        sttLatencyMS = 0
    }
}
