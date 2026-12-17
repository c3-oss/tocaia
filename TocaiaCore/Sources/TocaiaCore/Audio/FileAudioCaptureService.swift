import Foundation
import os

public final class FileAudioCaptureService: AudioCaptureService, @unchecked Sendable {
    public let framesBroadcast = Broadcast<PCMFrame>()
    public let levelsBroadcast = Broadcast<AudioLevel>()
    public let completionBroadcast = Broadcast<Void>()

    private let url: URL
    private let speedup: Double
    private let chunkSamples: Int
    private let chunkDurationNS: UInt64
    private let pcm: Data
    private let totalFrames: Int

    private let lock = OSAllocatedUnfairLock()
    private var state: State = .idle
    private var nextChunkIndex: Int = 0
    private var producer: Task<Void, Never>?

    private enum State {
        case idle
        case running
        case paused
        case finished
        case stopped
    }

    public init(wavURL: URL, speedup: Double = 1.0, chunkMS: Int = 20) throws {
        let decoded = try WAVReader.decode(contentsOf: wavURL)
        let clampedSpeedup = max(0.1, min(speedup, 4.0))
        let clampedChunkMS = max(5, min(chunkMS, 100))
        let samplesPerChunk = decoded.sampleRate * clampedChunkMS / 1000
        let nsPerChunk = UInt64(Double(clampedChunkMS) * 1_000_000.0 / clampedSpeedup)

        self.url = wavURL
        self.speedup = clampedSpeedup
        self.chunkSamples = samplesPerChunk
        self.chunkDurationNS = nsPerChunk
        self.pcm = decoded.pcm
        self.totalFrames = decoded.pcm.count / 2
    }

    public var sources: [AudioSource] {
        get async {
            [
                AudioSource(
                    id: "file-mic",
                    kind: .microphone,
                    label: "File · \(url.lastPathComponent)",
                    deviceName: url.path
                ),
            ]
        }
    }

    public func levels() -> AsyncStream<AudioLevel> {
        levelsBroadcast.subscribe(bufferingPolicy: .bufferingNewest(1))
    }

    public func microphoneFrames() -> AsyncStream<PCMFrame> {
        framesBroadcast.subscribe(bufferingPolicy: .bufferingNewest(80))
    }

    public func awaitCompletion() -> AsyncStream<Void> {
        lock.withLock {
            if case .finished = state {
                return AsyncStream { continuation in
                    continuation.yield(())
                    continuation.finish()
                }
            }
            return completionBroadcast.subscribe(bufferingPolicy: .bufferingNewest(1))
        }
    }

    public func start() async throws {
        lock.withLock {
            guard case .idle = state else { return }
            state = .running
            spawnProducer(fromChunk: 0)
        }
    }

    public func pause() async {
        let task = lock.withLock { () -> Task<Void, Never>? in
            guard case .running = state else { return nil }
            state = .paused
            return producer
        }
        task?.cancel()
        await task?.value
    }

    @discardableResult
    public func resume() async -> Bool {
        let previous = lock.withLock { () -> Task<Void, Never>? in
            guard case .paused = state else { return nil }
            return producer
        }
        await previous?.value
        return lock.withLock {
            guard case .paused = state else { return false }
            state = .running
            spawnProducer(fromChunk: nextChunkIndex)
            return true
        }
    }

    public func stop() async {
        let task = lock.withLock { () -> Task<Void, Never>? in
            if case .finished = state { return producer }
            state = .stopped
            return producer
        }
        task?.cancel()
        await task?.value
        framesBroadcast.finish()
        levelsBroadcast.finish()
        completionBroadcast.finish()
    }

    public var totalDurationSeconds: Double {
        Double(totalFrames) / 24_000.0
    }

    public var urlPath: String { url.path }
    public var fileURL: URL { url }

    private func spawnProducer(fromChunk startChunk: Int) {
        let frames = framesBroadcast
        let levels = levelsBroadcast
        let completion = completionBroadcast
        let pcm = self.pcm
        let chunkSamples = self.chunkSamples
        let chunkDurationNS = self.chunkDurationNS
        let totalFrames = self.totalFrames
        let chunkBytes = chunkSamples * 2

        let task = Task.detached(priority: .userInitiated) { [weak self] in
            let anchor = ContinuousClock.now
            var producedChunks: UInt64 = 0
            var nextChunk = startChunk
            while !Task.isCancelled {
                let currentChunk = nextChunk
                let sampleStart = currentChunk * chunkSamples
                if sampleStart >= totalFrames {
                    break
                }
                let byteStart = sampleStart * 2
                let byteEnd = min(byteStart + chunkBytes, pcm.count)
                let chunk = pcm.subdata(in: byteStart..<byteEnd)
                let frameCount = chunk.count / 2

                let frame = PCMFrame(samples: chunk, frameCount: frameCount)
                frames.send(frame)

                let rawRMS = RMSCalculator.rms(int16PCM: chunk)
                levels.send(
                    AudioLevel(source: .microphone, value: RMSCalculator.displayLevel(from: rawRMS))
                )

                let advancedTo = currentChunk + 1
                nextChunk = advancedTo
                self?.setNextChunkIndex(advancedTo)

                producedChunks += 1
                let elapsedFromStart = ContinuousClock.now - anchor
                let elapsedNS = UInt64(elapsedFromStart.components.attoseconds / 1_000_000_000)
                    + UInt64(elapsedFromStart.components.seconds) * 1_000_000_000
                let targetNS = producedChunks * chunkDurationNS
                if targetNS > elapsedNS {
                    let sleepNS = targetNS - elapsedNS
                    try? await Task.sleep(nanoseconds: sleepNS)
                }
            }

            if !Task.isCancelled, let alive = self, alive.markFinishedIfRunning() {
                completion.send(())
                frames.finish()
                levels.finish()
                completion.finish()
            }
        }
        producer = task
    }

    private func setNextChunkIndex(_ value: Int) {
        lock.withLock { nextChunkIndex = value }
    }

    private func markFinishedIfRunning() -> Bool {
        lock.withLock {
            if case .running = state {
                state = .finished
                return true
            }
            return false
        }
    }
}
