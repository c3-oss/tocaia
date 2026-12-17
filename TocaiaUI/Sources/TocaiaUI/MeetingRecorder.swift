import Foundation
import TocaiaCore

enum MeetingWrite: Hashable {
    case session, transcript, link, screenshot, feedback, summary
}

@MainActor
final class MeetingRecorder {
    private let meetingID: Meeting.ID
    private let store: any MeetingStore
    private let capture: any ScreenshotCaptureService
    private let visionEnabled: @MainActor () -> Bool
    private let onVisionEvent: @MainActor (String) -> Void
    private let onWrite: @MainActor (MeetingWrite, Bool) -> Void

    private var transcriptTask: Task<Void, Never>?
    private var writeTask: Task<Void, Never>?
    private var partialTimer: Task<Void, Never>?
    private var pending: [TranscriptSegment.ID: TranscriptSegment] = [:]
    private var failedFinals: [TranscriptSegment.ID: TranscriptSegment] = [:]
    private var retryOnRecovery: Set<TranscriptSegment.ID> = []
    private var screenshotTask: Task<Void, Never>?
    private var lastCapture: ContinuousClock.Instant?
    private var listeningSince: Date? = .now

    init(
        meetingID: Meeting.ID,
        store: any MeetingStore,
        transcript: any TranscriptService,
        capture: any ScreenshotCaptureService,
        visionEnabled: @escaping @MainActor () -> Bool,
        onVisionEvent: @escaping @MainActor (String) -> Void,
        onWrite: @escaping @MainActor (MeetingWrite, Bool) -> Void
    ) {
        self.meetingID = meetingID
        self.store = store
        self.capture = capture
        self.visionEnabled = visionEnabled
        self.onVisionEvent = onVisionEvent
        self.onWrite = onWrite

        let segments = transcript.stream()
        transcriptTask = Task { [weak self] in
            for await segment in segments {
                self?.receive(segment)
            }
        }
    }

    func recordMeetingLinks(_ mentions: [LinkMention]) {
        guard listeningSince != nil else { return }
        for mention in mentions {
            save(mention)
        }
    }

    func recordAcceptance(_ suggestion: Suggestion, in feedback: any SuggestionFeedbackStore) {
        guard let listeningSince, suggestion.timestamp >= listeningSince else { return }
        enqueue(.feedback) { [meetingID] in
            try await feedback.recordAcceptedSuggestion(suggestion, meetingID: meetingID)
        }
    }

    func suspend() {
        listeningSince = nil
        screenshotTask?.cancel()
        flushPartials()
    }

    func resume() {
        listeningSince = .now
    }

    func finish(endsWithTranscript: Bool) async {
        suspend()
        if let transcriptTask {
            // Custom providers can leave the stream open beyond a meeting.
            let deadline = endsWithTranscript ? nil : Task {
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled { transcriptTask.cancel() }
            }
            await transcriptTask.value
            deadline?.cancel()
        }
        flushPartials()
        await writeTask?.value
        if !failedFinals.isEmpty {
            for id in failedFinals.keys { await retryFinal(id) }
            onWrite(.transcript, failedFinals.isEmpty)
        }
        await screenshotTask?.value
    }

    private func receive(_ segment: TranscriptSegment) {
        if segment.isFinal {
            pending[segment.id] = nil
            save(segment)
            for url in LinkExtractor.urls(in: segment.text) {
                save(LinkExtractor.mention(from: url, sourceLabel: "transcript"))
            }
            considerScreenshot(segment)
        } else {
            pending[segment.id] = segment
            if partialTimer == nil {
                partialTimer = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { self?.flushPartials() }
                }
            }
        }
    }

    private func flushPartials() {
        partialTimer?.cancel()
        partialTimer = nil
        for segment in pending.values {
            save(segment)
        }
        pending.removeAll(keepingCapacity: true)
    }

    private func save(_ segment: TranscriptSegment) {
        enqueue(.transcript) { [self] in
            do {
                try await store.appendSegment(segment, to: meetingID)
            } catch {
                if segment.isFinal {
                    failedFinals[segment.id] = segment
                    retryOnRecovery.insert(segment.id)
                }
                throw error
            }
            if segment.isFinal {
                failedFinals[segment.id] = nil
                retryOnRecovery.remove(segment.id)
            }
            // Each failed final gets one live retry and one last attempt at drain.
            if let id = retryOnRecovery.popFirst() { await retryFinal(id) }
        }
    }

    private func retryFinal(_ id: TranscriptSegment.ID) async {
        guard let segment = failedFinals[id] else { return }
        do {
            try await store.appendSegment(segment, to: meetingID)
            failedFinals[id] = nil
        } catch {
            onWrite(.transcript, false)
        }
    }

    private func save(_ mention: LinkMention) {
        enqueue(.link) { [store, meetingID] in
            try await store.appendLink(mention, to: meetingID)
        }
    }

    // A slow partial must never overwrite its final or delay the next stream read.
    private func enqueue(_ kind: MeetingWrite, _ write: @escaping @MainActor () async throws -> Void) {
        let previous = writeTask
        writeTask = Task {
            await previous?.value
            do {
                try await write()
                if kind != .transcript || failedFinals.isEmpty { onWrite(kind, true) }
            } catch {
                onWrite(kind, false)
            }
        }
    }

    private func considerScreenshot(_ segment: TranscriptSegment) {
        guard let listeningSince, segment.timestamp >= listeningSince, screenshotTask == nil, visionEnabled() else { return }
        if let lastCapture, lastCapture.duration(to: .now) < .seconds(90) { return }
        guard let trigger = ScreenshotTriggerDetector.match(in: segment.text) else { return }
        screenshotTask = Task {
            defer { screenshotTask = nil }
            guard !Task.isCancelled, visionEnabled() else { return }
            lastCapture = .now
            let screenshot: MeetingScreenshot
            do {
                screenshot = try await capture.capture(for: meetingID, triggerPhrase: trigger)
            } catch ScreenshotCaptureError.ioFailed {
                onVisionEvent("error screenshot persistence")
                onWrite(.screenshot, false)
                return
            } catch {
                if !Task.isCancelled { onVisionEvent("error screenshot capture") }
                return
            }
            guard !Task.isCancelled, visionEnabled() else {
                await capture.discard(screenshot, for: meetingID)
                return
            }
            do {
                try await store.appendScreenshot(screenshot, to: meetingID)
                onWrite(.screenshot, true)
                onVisionEvent("emit screenshot ocr_chars=\(screenshot.ocrText.count)")
            } catch {
                await capture.discard(screenshot, for: meetingID)
                onVisionEvent("error screenshot persistence")
                onWrite(.screenshot, false)
            }
        }
    }
}
