import Foundation
import Testing
@testable import TocaiaCore

@Suite("MeetingCoordinator")
struct MeetingCoordinatorTests {
    @Test("Coordinator emits listening, transcript, suggestion, and stopped events in order")
    func emitsLifecycleAndPayloadEvents() async throws {
        let scenario = SampleScenarios.enUSPostmortem()
        let referenceDate = Date()
        let transcript = ReplayTranscriptService(
            turns: scenario.script.turns.map {
                ReplayTranscriptService.Turn(
                    speakerName: $0.speaker,
                    isSelf: false,
                    text: $0.text,
                    delaySeconds: 0.1
                )
            },
            referenceDate: referenceDate,
            speedup: 200
        )
        let suggestions = ScriptedSuggestionService(
            triggers: scenario.stubSuggestionTriggers ?? [],
            transcript: transcript
        )
        let coordinator = MeetingCoordinator(
            components: .init(
                audio: nil,
                transcript: transcript,
                suggestions: suggestions
            ),
            referenceDate: referenceDate
        )

        let events = coordinator.events()
        let inbox = EventInbox()
        let collector = Task { [inbox] in
            for await event in events {
                await inbox.append(event)
            }
        }
        await coordinator.start()
        await transcript.play()
        await coordinator.stop()
        await collector.value
        let collected = await inbox.events

        let kinds = collected.compactMap { event -> String? in
            switch event {
            case .lifecycle(let payload): return "lifecycle:\(payload.kind)"
            case .transcript:             return "transcript"
            case .suggestion:             return "suggestion"
            case .error:                  return "error"
            }
        }
        #expect(kinds.first == "lifecycle:listening")
        #expect(kinds.last == "lifecycle:stopped")
        #expect(kinds.contains("transcript"))
        #expect(kinds.contains("suggestion"))
    }

    @Test("Pause/resume transitions are reflected in coordinator state and events")
    func pauseResumeTransitions() async throws {
        let referenceDate = Date()
        let transcript = ReplayTranscriptService(
            turns: [],
            referenceDate: referenceDate,
            speedup: 1
        )
        let suggestions = ScriptedSuggestionService(triggers: [], transcript: transcript)
        let coordinator = MeetingCoordinator(
            components: .init(
                audio: nil,
                transcript: transcript,
                suggestions: suggestions
            ),
            referenceDate: referenceDate
        )
        await coordinator.start()
        var state = await coordinator.currentState
        #expect(state == .listening)
        await coordinator.pause()
        state = await coordinator.currentState
        #expect(state == .paused)
        await coordinator.resume()
        state = await coordinator.currentState
        #expect(state == .listening)
        await coordinator.stop()
        state = await coordinator.currentState
        #expect(state == .stopped)
    }

    @Test("Audio startup failure finishes the event stream so consumers do not hang")
    func audioStartFailureFinishesStream() async {
        let referenceDate = Date()
        let transcript = ReplayTranscriptService(turns: [], referenceDate: referenceDate, speedup: 1)
        let suggestions = ScriptedSuggestionService(triggers: [], transcript: transcript)
        let coordinator = MeetingCoordinator(
            components: .init(
                audio: FailingAudioCaptureService(),
                transcript: transcript,
                suggestions: suggestions
            ),
            referenceDate: referenceDate
        )

        let events = coordinator.events()
        let inbox = EventInbox()
        // No explicit stop(): the loop must terminate because start() finished
        // the broadcast. If finish() is missing this collector never returns.
        let collector = Task { [inbox] in
            for await event in events {
                await inbox.append(event)
            }
        }
        await coordinator.start()
        await collector.value

        let collected = await inbox.events
        let kinds = collected.compactMap { event -> String? in
            if case .lifecycle(let payload) = event { return payload.kind }
            if case .error = event { return "error" }
            return nil
        }
        #expect(kinds.contains("error"))
        #expect(kinds.last == "stopped")
        let state = await coordinator.currentState
        #expect(state == .stopped)
    }

    @Test("A failed resume leaves the coordinator paused and emits an audio error")
    func failedResume() async {
        let coordinator = MeetingCoordinator(
            components: .init(
                audio: FailedResumeSource(),
                transcript: ReplayTranscriptService(turns: []),
                suggestions: StubSuggestionService()
            )
        )
        let stream = coordinator.events()
        await coordinator.start()
        await coordinator.pause()
        await coordinator.resume()
        #expect(await coordinator.currentState == .paused)
        await coordinator.stop()
        var phases = [String]()
        for await event in stream {
            if case .error(let error) = event { phases.append(error.phase) }
        }
        #expect(phases == ["audio.resume"])
    }

    @Test("Final transcription drained during stop arrives before stopped")
    func finalDuringStop() async {
        let coordinator = MeetingCoordinator(
            components: .init(transcript: FinalOnStopTranscript(), suggestions: StubSuggestionService())
        )
        let events = coordinator.events()
        await coordinator.start()
        await coordinator.stop()
        await coordinator.awaitFinished()
        var kinds = [String]()
        for await event in events {
            switch event {
            case .transcript(let segment) where segment.isFinal: kinds.append(segment.text)
            case .lifecycle(let payload): kinds.append(payload.kind)
            default: break
            }
        }
        #expect(kinds == ["listening", "final", "stopped"])
    }

    @Test("MeetingEvent JSONL encoding includes a stable type discriminator")
    func jsonlIncludesTypeDiscriminator() {
        let lifecycle = MeetingEvent.lifecycle(.init(kind: "listening", elapsedSeconds: 0))
        let transcriptEvent = MeetingEvent.transcript(.init(speaker: "Ana", text: "hi", elapsedSeconds: 1.0, isFinal: true))
        let suggestionEvent = MeetingEvent.suggestion(.init(title: "t", body: "b", elapsedSeconds: 2.0))
        let errorEvent = MeetingEvent.error(.init(phase: "audio.start", message: "fail", elapsedSeconds: 3))
        #expect(lifecycle.jsonl.contains("\"type\":\"lifecycle\""))
        #expect(transcriptEvent.jsonl.contains("\"type\":\"transcript\""))
        #expect(suggestionEvent.jsonl.contains("\"type\":\"suggestion\""))
        #expect(errorEvent.jsonl.contains("\"type\":\"error\""))
    }

    @Test("File EOF drains final speech while suggestions remain active", .timeLimit(.minutes(1)))
    func fileEOFDrainsSpeechBeforeGrace() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try WAVWriter.encode(pcm: Data(count: 960), sampleRate: 24_000).write(to: url)
        let source = try FileAudioCaptureService(wavURL: url)
        let transcript = FinalOnStopTranscript()
        let suggestions = ScriptedSuggestionService(
            triggers: [.init(matches: ["last question"], title: "answer", body: "details")],
            transcript: transcript
        )
        let coordinator = MeetingCoordinator(
            components: .init(audio: source, transcript: transcript, suggestions: suggestions)
        )
        let events = coordinator.events()
        await coordinator.start()
        for await _ in source.awaitCompletion() {}
        await coordinator.notifyAudioEOF()

        var receivedAnswer = false
        for await event in events {
            if case .suggestion(let card) = event {
                receivedAnswer = card.title == "answer"
                break
            }
        }
        #expect(receivedAnswer)
        #expect(await coordinator.currentState == .listening)
        await coordinator.stop()
    }

    @Test("notifyAudioEOF emits a lifecycle event with kind audio_eof while listening")
    func audioEOFEmitsLifecycleEvent() async {
        let referenceDate = Date()
        let transcript = ReplayTranscriptService(turns: [], referenceDate: referenceDate, speedup: 1)
        let suggestions = ScriptedSuggestionService(triggers: [], transcript: transcript)
        let coordinator = MeetingCoordinator(
            components: .init(
                audio: nil,
                transcript: transcript,
                suggestions: suggestions
            ),
            referenceDate: referenceDate
        )

        let events = coordinator.events()
        let inbox = EventInbox()
        let collector = Task { [inbox] in
            for await event in events {
                await inbox.append(event)
            }
        }
        await coordinator.start()
        await coordinator.notifyAudioEOF(detail: "file_source_complete")
        await coordinator.stop()
        await collector.value
        let collected = await inbox.events

        let lifecycleKinds = collected.compactMap { event -> String? in
            if case .lifecycle(let payload) = event { return payload.kind }
            return nil
        }
        #expect(lifecycleKinds.contains("audio_eof"))
        if let idxEOF = lifecycleKinds.firstIndex(of: "audio_eof"),
           let idxStopped = lifecycleKinds.firstIndex(of: "stopped") {
            #expect(idxEOF < idxStopped)
        }
    }
}

actor EventInbox {
    private(set) var events: [MeetingEvent] = []
    func append(_ event: MeetingEvent) {
        events.append(event)
    }
}

private final class FinalOnStopTranscript: TranscriptService {
    let finishesStreamOnStop = true
    private let segments = Broadcast<TranscriptSegment>()
    var backlog: [TranscriptSegment] { [] }
    func stream() -> AsyncStream<TranscriptSegment> { segments.subscribe() }
    func disconnect() async {
        segments.send(.init(timestamp: Date(), speaker: .me, text: "last question"))
    }
    func stop() async {
        segments.send(.init(timestamp: Date(), speaker: .me, text: "final"))
        segments.finish()
    }
}

private struct AudioStartError: Error {}

private final class FailingAudioCaptureService: AudioCaptureService, @unchecked Sendable {
    var sources: [AudioSource] { get async { [] } }
    func levels() -> AsyncStream<AudioLevel> { AsyncStream { $0.finish() } }
    func start() async throws { throw AudioStartError() }
    func stop() async {}
}

private final class FailedResumeSource: AudioCaptureService {
    var sources: [AudioSource] { [] }
    func levels() -> AsyncStream<AudioLevel> { AsyncStream { $0.finish() } }
    func start() async throws {}
    func stop() async {}
    func resume() async -> Bool { false }
}
