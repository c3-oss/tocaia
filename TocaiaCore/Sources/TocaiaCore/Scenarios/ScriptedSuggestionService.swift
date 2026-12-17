import Foundation

public final class ScriptedSuggestionService: SuggestionService, @unchecked Sendable {
    private let triggers: [StubSuggestionTrigger]
    private let transcript: any TranscriptService
    private let broadcast = Broadcast<Suggestion>()
    private let lock = NSLock()
    private var recentList: [Suggestion] = []
    private var streamTask: Task<Void, Never>?
    private var emitted: Set<String> = []

    public init(triggers: [StubSuggestionTrigger], transcript: any TranscriptService) {
        self.triggers = triggers
        self.transcript = transcript
    }

    public var recent: [Suggestion] {
        get async { lock.withLock { recentList } }
    }

    public func stream() -> AsyncStream<Suggestion> {
        broadcast.subscribe()
    }

    public func simulate(_ suggestion: Suggestion) {
        lock.withLock { recentList.insert(suggestion, at: 0) }
        broadcast.send(suggestion)
    }

    public func start(initialContext: String? = nil) {
        lock.withLock {
            guard streamTask == nil else { return }
            let stream = transcript.stream()
            streamTask = Task { [weak self] in
                for await segment in stream {
                    if Task.isCancelled { return }
                    if segment.isFinal { self?.evaluate(segment: segment) }
                }
            }
        }
    }

    public func stop() async {
        let snapshot = lock.withLock {
            let s = streamTask
            streamTask = nil
            return s
        }
        snapshot?.cancel()
        await snapshot?.value
        broadcast.finish()
    }

    private func evaluate(segment: TranscriptSegment) {
        let lowered = segment.text.lowercased()
        for trigger in triggers {
            let key = trigger.title + "|" + trigger.body
            let alreadyEmitted = lock.withLock { emitted.contains(key) }
            if alreadyEmitted { continue }
            for needle in trigger.matches {
                if needle.isEmpty { continue }
                if lowered.contains(needle.lowercased()) {
                    let suggestion = Suggestion(
                        origin: .llm,
                        title: trigger.title,
                        body: trigger.body,
                        badge: nil,
                        primaryURL: nil,
                        timestamp: .now,
                        reason: trigger.reason
                    )
                    lock.withLock {
                        emitted.insert(key)
                        recentList.insert(suggestion, at: 0)
                    }
                    broadcast.send(suggestion)
                    break
                }
            }
        }
    }
}
