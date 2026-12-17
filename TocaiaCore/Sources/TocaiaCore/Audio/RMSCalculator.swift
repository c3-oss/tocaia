import Foundation

public enum RMSCalculator {
    public static func rms(_ samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sumSquares: Float = 0
        for sample in samples {
            sumSquares += sample * sample
        }
        let mean = sumSquares / Float(samples.count)
        return sqrt(mean)
    }

    public static func rms(_ samples: [Float]) -> Float {
        samples.withUnsafeBufferPointer { rms($0) }
    }

    public static func rms(int16PCM data: Data) -> Float {
        let sampleCount = data.count / 2
        guard sampleCount > 0 else { return 0 }
        var sumSquares: Double = 0
        data.withUnsafeBytes { raw in
            let int16Buf = raw.bindMemory(to: Int16.self)
            for sample in int16Buf {
                let normalized = Double(sample) / Double(Int16.max)
                sumSquares += normalized * normalized
            }
        }
        return Float(sqrt(sumSquares / Double(sampleCount)))
    }

    public static func displayLevel(from rms: Float) -> Float {
        let clamped = max(0, min(1, rms))
        let curved = pow(clamped, 0.4)
        return min(1, curved * 1.4)
    }
}
