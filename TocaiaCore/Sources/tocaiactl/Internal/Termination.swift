import Darwin
import Dispatch

extension CLI {
    static func withTerminationHandler(_ operation: @escaping @Sendable () async throws -> Void) async throws {
        // A caught signal returns to its default disposition in exec'd subprocesses.
        let previous = Darwin.signal(SIGTERM) { _ in }
        let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global())
        let worker = Task {
            try Task.checkCancellation()
            try await operation()
            try Task.checkCancellation()
        }
        termination.setEventHandler { worker.cancel() }
        termination.activate()
        defer {
            termination.cancel()
            _ = Darwin.signal(SIGTERM, previous)
        }
        try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }
}
