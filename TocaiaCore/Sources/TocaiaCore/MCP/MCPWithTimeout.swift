import Foundation

/// Run an async operation with a timeout, throwing `onTimeout()` if it elapses first.
func withTimeout<T: Sendable>(
    seconds: TimeInterval,
    onTimeout: @Sendable @escaping () -> Error,
    onTimeoutCleanup: (@Sendable () async -> Void)? = nil,
    operation: @Sendable @escaping () async throws -> T
) async throws -> T {
    let winner = TimeoutWinner()
    let timeoutNanoseconds = TimeoutDuration.nanoseconds(for: seconds)

    return try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask {
            do {
                let value = try await operation()
                guard winner.claim() else {
                    return try await waitForCancellation()
                }
                return value
            } catch {
                guard winner.claim() else {
                    return try await waitForCancellation()
                }
                throw error
            }
        }
        group.addTask {
            try await Task.sleep(nanoseconds: timeoutNanoseconds)
            guard winner.claim() else {
                return try await waitForCancellation()
            }
            if let onTimeoutCleanup {
                _ = Task {
                    await onTimeoutCleanup()
                }
            }
            throw onTimeout()
        }
        do {
            let result = try await group.next()!
            group.cancelAll()
            return result
        } catch {
            group.cancelAll()
            throw error
        }
    }
}

private final class TimeoutWinner: @unchecked Sendable {
    private let lock = NSLock()
    private var hasWinner = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !hasWinner else { return false }
        hasWinner = true
        return true
    }
}

private enum TimeoutDuration {
    static func nanoseconds(for seconds: TimeInterval) -> UInt64 {
        guard seconds > 0 else { return 0 }
        let nanoseconds = seconds * 1_000_000_000
        guard nanoseconds < Double(UInt64.max) else { return UInt64.max }
        return UInt64(nanoseconds)
    }
}

private func waitForCancellation<T>() async throws -> T {
    while true {
        try await Task.sleep(nanoseconds: UInt64.max)
    }
}
