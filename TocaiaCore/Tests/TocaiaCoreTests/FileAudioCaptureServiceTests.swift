import Foundation
import Testing
@testable import TocaiaCore

@Suite("FileAudioCaptureService", .timeLimit(.minutes(1)))
struct FileAudioCaptureServiceTests {
    @Test("emits the expected number of frames for a short fixture and completes")
    func emitsAllFramesAndCompletes() async throws {
        let url = try writeTemporaryWAV(samples: 24_000)
        defer { try? FileManager.default.removeItem(at: url) }

        let source = try FileAudioCaptureService(wavURL: url, speedup: 4.0, chunkMS: 20)
        #expect(source.totalDurationSeconds > 0.99 && source.totalDurationSeconds < 1.01)

        let frameStream = source.microphoneFrames()
        try await source.start()

        var collected = 0
        var totalSamples = 0
        for await frame in frameStream {
            collected += 1
            totalSamples += frame.frameCount
        }
        #expect(collected == 50)
        #expect(totalSamples == 24_000)
    }

    @Test("emits an audio-completion signal on EOF")
    func emitsCompletionSignal() async throws {
        let url = try writeTemporaryWAV(samples: 4_800)
        defer { try? FileManager.default.removeItem(at: url) }

        let source = try FileAudioCaptureService(wavURL: url, speedup: 4.0, chunkMS: 20)
        let completion = source.awaitCompletion()
        try await source.start()
        var earlyCount = 0
        for await _ in completion { earlyCount += 1 }
        #expect(earlyCount == 1)

        var lateCount = 0
        for await _ in source.awaitCompletion() { lateCount += 1 }
        #expect(lateCount == 1)
        #expect(await source.resume() == false)
    }

    @Test("levels broadcast emits non-zero RMS for a sine fixture")
    func emitsNonZeroRMS() async throws {
        let url = try writeTemporaryWAV(samples: 4_800) { i in
            Int16(sin(Double(i) * 0.05) * 8_000)
        }
        defer { try? FileManager.default.removeItem(at: url) }

        let source = try FileAudioCaptureService(wavURL: url, speedup: 4.0, chunkMS: 20)
        let levels = source.levels()
        try await source.start()
        for await _ in source.awaitCompletion() {}
        var sawPositive = false
        for await level in levels where level.value > 0.01 {
            sawPositive = true
        }
        #expect(sawPositive)
    }

    private func writeTemporaryWAV(
        samples: Int,
        generator: (Int) -> Int16 = { _ in 0 }
    ) throws -> URL {
        var pcm = Data(capacity: samples * 2)
        for i in 0..<samples {
            let value = generator(i)
            let bits = UInt16(bitPattern: value)
            pcm.append(UInt8(bits & 0xff))
            pcm.append(UInt8((bits >> 8) & 0xff))
        }
        let wav = WAVWriter.encode(pcm: pcm, sampleRate: 24_000, channels: 1, bitsPerSample: 16)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tocaia-file-source-\(UUID().uuidString).wav")
        try wav.write(to: url, options: .atomic)
        return url
    }
}
