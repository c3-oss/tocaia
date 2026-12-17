import Foundation

public protocol AudioCaptureService: AnyObject, Sendable {
    var sources: [AudioSource] { get async }
    func levels() -> AsyncStream<AudioLevel>
    func microphoneFrames() -> AsyncStream<PCMFrame>
    func systemAudioFrames() -> AsyncStream<PCMFrame>
    func start() async throws
    func stop() async
    func pause() async
    @discardableResult func resume() async -> Bool
}

public extension AudioCaptureService {
    func pause() async {}
    @discardableResult func resume() async -> Bool { true }
    func microphoneFrames() -> AsyncStream<PCMFrame> {
        AsyncStream { $0.finish() }
    }
    func systemAudioFrames() -> AsyncStream<PCMFrame> {
        AsyncStream { $0.finish() }
    }
}

public final class StubAudioCaptureService: AudioCaptureService, @unchecked Sendable {
    public init() {}

    public var sources: [AudioSource] {
        get async {
            [
                AudioSource(id: "mic", kind: .microphone, label: "Microphone (Input)", deviceName: "MacBook Pro Microphone"),
                AudioSource(id: "system", kind: .system, label: "System Audio (Output)", deviceName: "Internal Output (Core Audio)"),
            ]
        }
    }

    public func levels() -> AsyncStream<AudioLevel> {
        AsyncStream { continuation in
            let task = Task {
                let start = Date()
                while !Task.isCancelled {
                    let t = Date().timeIntervalSince(start)
                    let mic = Float(0.35 + 0.45 * abs(sin(t * 2.1)))
                    let sys = Float(0.45 + 0.40 * abs(sin(t * 1.7 + 0.6)))
                    continuation.yield(AudioLevel(source: .microphone, value: mic))
                    continuation.yield(AudioLevel(source: .system, value: sys))
                    try? await Task.sleep(nanoseconds: 33_000_000)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func start() async throws {}
    public func stop() async {}
}
