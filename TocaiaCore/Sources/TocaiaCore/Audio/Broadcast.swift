import Foundation
import os

public final class Broadcast<Value: Sendable>: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var continuations: [UUID: AsyncStream<Value>.Continuation] = [:]
    private var finished = false

    public init() {}

    public func subscribe(
        bufferingPolicy: AsyncStream<Value>.Continuation.BufferingPolicy = .unbounded
    ) -> AsyncStream<Value> {
        AsyncStream(bufferingPolicy: bufferingPolicy) { continuation in
            let id = UUID()
            self.lock.lock()
            if self.finished {
                self.lock.unlock()
                continuation.finish()
                return
            }
            self.continuations[id] = continuation
            self.lock.unlock()
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.lock.lock()
                self.continuations.removeValue(forKey: id)
                self.lock.unlock()
            }
        }
    }

    public func send(_ value: Value) {
        lock.lock()
        let snapshot = Array(continuations.values)
        lock.unlock()
        for continuation in snapshot {
            continuation.yield(value)
        }
    }

    public func finish() {
        lock.lock()
        let snapshot = Array(continuations.values)
        continuations.removeAll()
        finished = true
        lock.unlock()
        for continuation in snapshot {
            continuation.finish()
        }
    }
}
