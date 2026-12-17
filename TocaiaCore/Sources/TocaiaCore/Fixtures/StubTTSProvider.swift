import Foundation

public struct StubTTSProvider: TTSProvider {
    public let id = "stub"
    public let model = "deterministic-sine"
    private let charactersPerSecond: Double
    private let sampleRate: Int

    public init(charactersPerSecond: Double = 14.0, sampleRate: Int = 24_000) {
        self.charactersPerSecond = charactersPerSecond
        self.sampleRate = sampleRate
    }

    public func synthesize(_ request: TTSRequest) async throws -> TTSResult {
        let trimmed = request.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = max(trimmed.count, 1)
        let duration = max(Double(chars) / charactersPerSecond, 0.4)
        let frequency = Self.frequency(forSpeaker: request.speakerName)
        let pcm = Self.generatePCM(
            durationSeconds: duration,
            frequency: frequency,
            sampleRate: sampleRate,
            envelope: trimmed
        )
        return TTSResult(pcm: pcm, sampleRate: sampleRate, channels: 1)
    }

    static func frequency(forSpeaker name: String) -> Double {
        var hash: UInt64 = 14695981039346656037
        for byte in name.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        let bucket = Double(hash % 12)
        return 140.0 + bucket * 22.0
    }

    static func generatePCM(
        durationSeconds: Double,
        frequency: Double,
        sampleRate: Int,
        envelope text: String
    ) -> Data {
        let totalFrames = Int(durationSeconds * Double(sampleRate))
        var samples = [Int16]()
        samples.reserveCapacity(totalFrames)
        let twoPi = 2.0 * Double.pi
        let textLength = max(text.count, 1)
        for i in 0..<totalFrames {
            let t = Double(i) / Double(sampleRate)
            let progress = Double(i) / Double(totalFrames)
            let textIndex = min(textLength - 1, Int(progress * Double(textLength)))
            let charScalar = text.unicodeScalars[
                text.unicodeScalars.index(text.unicodeScalars.startIndex, offsetBy: textIndex)
            ].value
            let amplitudeBase = 0.18 + 0.10 * sin(twoPi * 1.7 * t)
            let charJitter = Double(charScalar % 30) / 600.0
            let amplitude = min(0.45, max(0.05, amplitudeBase + charJitter))
            let envelopeAttack = min(1.0, t / 0.08)
            let envelopeRelease = min(1.0, (durationSeconds - t) / 0.08)
            let env = min(envelopeAttack, envelopeRelease)
            let value = amplitude * env * sin(twoPi * frequency * t)
            let scaled = Int(value * Double(Int16.max))
            let clamped = max(Int(Int16.min), min(Int(Int16.max), scaled))
            samples.append(Int16(clamped))
        }
        return samples.withUnsafeBufferPointer { buf in
            Data(buffer: buf)
        }
    }
}
