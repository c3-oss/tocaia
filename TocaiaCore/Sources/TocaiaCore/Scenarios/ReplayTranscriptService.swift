import Foundation

public final class ReplayTranscriptService: TranscriptService, @unchecked Sendable {
    public struct Turn: Sendable {
        public let speakerName: String
        public let isSelf: Bool
        public let text: String
        public let delaySeconds: Double

        public init(speakerName: String, isSelf: Bool, text: String, delaySeconds: Double) {
            self.speakerName = speakerName
            self.isSelf = isSelf
            self.text = text
            self.delaySeconds = delaySeconds
        }
    }

    private let turns: [Turn]
    private let referenceDate: Date
    private let speedup: Double
    private let broadcast = Broadcast<TranscriptSegment>()
    private var emittedBacklog: [TranscriptSegment] = []
    private let lock = NSLock()

    public init(turns: [Turn], referenceDate: Date = Date(), speedup: Double = 1.0) {
        self.turns = turns
        self.referenceDate = referenceDate
        self.speedup = max(speedup, 0.0001)
    }

    public var backlog: [TranscriptSegment] {
        get async { lock.withLock { emittedBacklog } }
    }

    public func stream() -> AsyncStream<TranscriptSegment> {
        broadcast.subscribe()
    }

    public var finishesStreamOnStop: Bool { true }

    public func stop() async {
        broadcast.finish()
    }

    public func play() async {
        var clock: Double = 0
        for turn in turns {
            clock += turn.delaySeconds
            let sleep = max(turn.delaySeconds / speedup, 0)
            if sleep > 0 {
                try? await Task.sleep(nanoseconds: UInt64(sleep * 1_000_000_000))
            }
            let segment = TranscriptSegment(
                timestamp: referenceDate.addingTimeInterval(clock),
                speaker: turn.isSelf ? .me : .participant(name: turn.speakerName),
                text: turn.text,
                isFinal: true
            )
            lock.withLock { emittedBacklog.append(segment) }
            broadcast.send(segment)
        }
        broadcast.finish()
    }
}
