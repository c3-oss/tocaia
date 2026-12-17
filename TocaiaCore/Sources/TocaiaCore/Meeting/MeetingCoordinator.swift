import Foundation

public actor MeetingCoordinator {
    public struct Components: Sendable {
        public var audio: (any AudioCaptureService)?
        public var transcript: any TranscriptService
        public var suggestions: any SuggestionService
        public var language: String?
        public var inputContext: String?

        public init(
            audio: (any AudioCaptureService)? = nil,
            transcript: any TranscriptService,
            suggestions: any SuggestionService,
            language: String? = nil,
            inputContext: String? = nil
        ) {
            self.audio = audio
            self.transcript = transcript
            self.suggestions = suggestions
            self.language = language
            self.inputContext = inputContext
        }
    }

    public enum State: Sendable {
        case idle
        case listening
        case paused
        case stopped
    }

    private let components: Components
    private let referenceDate: Date
    private let eventBroadcast = Broadcast<MeetingEvent>()
    private var state: State = .idle
    private var transition: Task<Void, Never>?
    private var transcriptForwarder: Task<Void, Never>?
    private var suggestionForwarder: Task<Void, Never>?

    public init(components: Components, referenceDate: Date = Date()) {
        self.components = components
        self.referenceDate = referenceDate
    }

    public nonisolated func events() -> AsyncStream<MeetingEvent> {
        eventBroadcast.subscribe()
    }

    public var currentState: State { state }

    public func start() async {
        await enqueue { await $0.begin() }
    }

    public func pause() async {
        await enqueue { coordinator in
            guard coordinator.state == .listening else { return }
            let services = coordinator.components
            await services.transcript.suspend()
            await services.suggestions.suspend()
            await services.audio?.pause()
            coordinator.state = .paused
            coordinator.emit(.lifecycle(.init(kind: "paused", elapsedSeconds: coordinator.elapsed())))
        }
    }

    public func resume() async {
        await enqueue { coordinator in
            guard coordinator.state == .paused else { return }
            let services = coordinator.components
            if let audio = services.audio, !(await audio.resume()) {
                coordinator.emit(.error(.init(
                    phase: "audio.resume",
                    message: "Audio capture failed to resume",
                    elapsedSeconds: coordinator.elapsed()
                )))
                return
            }
            await services.transcript.resume()
            await services.suggestions.resume()
            coordinator.state = .listening
            coordinator.emit(.lifecycle(.init(kind: "resumed", elapsedSeconds: coordinator.elapsed())))
        }
    }

    public func stop() async {
        await enqueue { await $0.finish() }
    }

    private func enqueue(_ action: @escaping @Sendable (isolated MeetingCoordinator) async -> Void) async {
        let previous = transition
        let next = Task {
            await previous?.value
            await action(self)
        }
        transition = next
        await next.value
    }

    private func begin() async {
        guard state == .idle else { return }
        let filePlayback = components.audio is FileAudioCaptureService
        do {
            if !filePlayback { try await components.audio?.start() }
            let segments = components.transcript.stream()
            let cards = components.suggestions.stream()
            components.transcript.start(meetingID: UUID(), language: components.language)
            components.suggestions.start(initialContext: components.inputContext)
            if filePlayback { try await components.audio?.start() }
            state = .listening
            emit(.lifecycle(.init(kind: "listening", elapsedSeconds: elapsed())))
            transcriptForwarder = Task { [weak self] in
                for await segment in segments {
                    await self?.forwardTranscript(segment)
                }
            }
            suggestionForwarder = Task { [weak self] in
                for await card in cards {
                    await self?.forwardSuggestion(card)
                }
            }
        } catch {
            emit(.error(.init(phase: "audio.start", message: String(describing: error), elapsedSeconds: elapsed())))
            await finish(detail: "audio_start_failed")
        }
    }

    private func finish(detail: String? = nil) async {
        guard state != .stopped else { return }
        await components.audio?.stop()
        await components.suggestions.stop()
        await components.transcript.stop()
        if !components.transcript.finishesStreamOnStop { transcriptForwarder?.cancel() }
        suggestionForwarder?.cancel()
        await transcriptForwarder?.value
        await suggestionForwarder?.value
        transcriptForwarder = nil
        suggestionForwarder = nil
        state = .stopped
        emit(.lifecycle(.init(kind: "stopped", elapsedSeconds: elapsed(), detail: detail)))
        eventBroadcast.finish()
    }

    public func notifyAudioEOF(detail: String? = nil) async {
        await enqueue { coordinator in
            guard coordinator.state == .listening || coordinator.state == .paused else { return }
            coordinator.emit(.lifecycle(.init(kind: "audio_eof", elapsedSeconds: coordinator.elapsed(), detail: detail)))
            // Flush the last spoken turn while suggestions still have the full grace period.
            if coordinator.components.audio is FileAudioCaptureService {
                await coordinator.components.transcript.disconnect()
            }
        }
    }

    public nonisolated func emitTelemetry(source: String, message: String) {
        let now = Date().timeIntervalSince(referenceDate)
        eventBroadcast.send(
            .lifecycle(
                .init(
                    kind: "telemetry:\(source)",
                    elapsedSeconds: max(0, now),
                    detail: message
                )
            )
        )
    }

    public func awaitFinished() async {
        guard state != .stopped else { return }
        var iterator = events().makeAsyncIterator()
        while let event = await iterator.next() {
            if case .lifecycle(let payload) = event, payload.kind == "stopped" {
                return
            }
        }
    }

    private func forwardTranscript(_ segment: TranscriptSegment) {
        let payload = MeetingEvent.TranscriptEventPayload(
            speaker: segment.speaker.displayName,
            text: segment.text,
            elapsedSeconds: max(0, segment.timestamp.timeIntervalSince(referenceDate)),
            isFinal: segment.isFinal
        )
        emit(.transcript(payload))
    }

    private func forwardSuggestion(_ suggestion: Suggestion) {
        let payload = MeetingEvent.SuggestionEventPayload(
            title: suggestion.title,
            body: suggestion.body,
            reason: suggestion.reason,
            badge: suggestion.badge,
            elapsedSeconds: max(0, suggestion.timestamp.timeIntervalSince(referenceDate))
        )
        emit(.suggestion(payload))
    }

    private func emit(_ event: MeetingEvent) {
        eventBroadcast.send(event)
    }

    private func elapsed() -> Double {
        max(0, Date().timeIntervalSince(referenceDate))
    }
}
