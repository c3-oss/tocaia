import Foundation

public struct PCMFrame: Sendable {
    public let samples: Data
    public let frameCount: Int
    public let sampleRate: Int
    public let timestamp: Date

    public init(samples: Data, frameCount: Int, sampleRate: Int = 24_000, timestamp: Date = .now) {
        self.samples = samples
        self.frameCount = frameCount
        self.sampleRate = sampleRate
        self.timestamp = timestamp
    }

    public var durationMS: Double {
        Double(frameCount) * 1000.0 / Double(sampleRate)
    }
}
