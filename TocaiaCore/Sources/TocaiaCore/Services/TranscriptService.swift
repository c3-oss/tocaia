import Foundation
import os

public protocol TranscriptService: AnyObject, Sendable {
    var backlog: [TranscriptSegment] { get async }
    var finishesStreamOnStop: Bool { get }
    func stream() -> AsyncStream<TranscriptSegment>
    func start(meetingID: Meeting.ID?, language: String?)
    func suspend() async
    func resume() async
    /// Disconnects the provider while keeping subscribers attached to the meeting.
    func disconnect() async
    func stop() async
}

public extension TranscriptService {
    var finishesStreamOnStop: Bool { false }
    func start(meetingID: Meeting.ID?, language: String?) {}
    func suspend() async {}
    func resume() async {}
    func disconnect() async {}
    func stop() async {}
}

public final class StubTranscriptService: TranscriptService, @unchecked Sendable {
    public init() {}

    public let finishesStreamOnStop = true
    private let lock = OSAllocatedUnfairLock()
    private var segments = Broadcast<TranscriptSegment>()
    private var producer: Task<Void, Never>?
    private var suspended = false

    public var backlog: [TranscriptSegment] {
        get async { MockData.transcriptBacklog }
    }

    public func stream() -> AsyncStream<TranscriptSegment> {
        lock.withLock { segments.subscribe() }
    }

    public func start(meetingID: Meeting.ID?, language: String?) {
        lock.withLock {
            guard producer == nil else { return }
            suspended = false
            producer = Task { [weak self, segments] in
                let cycle = MockData.transcriptLoop
                var index = 0
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(6)) } catch { return }
                    guard let self else { return }
                    if self.lock.withLock({ self.suspended }) { continue }
                    let template = cycle[index % cycle.count]
                    segments.send(TranscriptSegment(
                        timestamp: Date(),
                        speaker: template.speaker,
                        text: template.text,
                        isFinal: true
                    ))
                    index += 1
                }
            }
        }
    }

    public func suspend() async {
        lock.withLock { suspended = true }
    }

    public func resume() async {
        lock.withLock { suspended = false }
    }

    public func stop() async {
        lock.withLock {
            producer?.cancel()
            producer = nil
            segments.finish()
            segments = Broadcast()
        }
    }
}
