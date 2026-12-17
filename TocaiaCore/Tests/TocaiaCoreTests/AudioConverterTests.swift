import AVFoundation
import Foundation
import Testing
@testable import TocaiaCore

@Suite("Live PCM conversion")
struct AudioConverterTests {
    @Test("One second of 20 ms blocks stays at 24,000 frames", arguments: [44_100, 48_000])
    func exactDuration(rate: Int) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1))
        let converter = try #require(TocaiaAudioConverter(inputFormat: format))
        let source = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate / 50)))
        source.frameLength = source.frameCapacity
        let samples = try #require(source.floatChannelData?[0])
        samples.update(repeating: 0.25, count: rate / 50)
        let output = try #require(AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 480))
        var total = 0
        for _ in 0..<50 {
            try #require(converter.convert(source, into: output))
            total += Int(output.frameLength)
        }
        #expect(total == 24_000)
        #expect(Float32ToInt16.convert([Float](repeating: 0.25, count: rate / 50), sourceSampleRate: Double(rate)).count == 960)
    }

    @Test("Native stereo data mixes both channels before resampling", arguments: [true, false])
    func stereo(interleaved: Bool) throws {
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            channels: 2,
            interleaved: interleaved
        ))
        let input = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
        input.frameLength = 4
        let channels = try #require(input.floatChannelData)
        for i in 0..<4 {
            channels[0][i * input.stride] = 0.25
            channels[1][i * input.stride] = 0.75
        }
        let ring = Float32RingBuffer(capacity: 4)
        ring.write(input.audioBufferList)
        #expect(ring.read(count: 4) == [0.5, 0.5, 0.5, 0.5])
    }

    @Test("A live drain joins split callbacks and rejects late samples after stop")
    func drainAndStop() async throws {
        let drain = try AudioFrameDrain(rate: 44_100)
        let frames = Broadcast<PCMFrame>()
        let stream = frames.subscribe()
        let samples = [Float](repeating: 0.25, count: 882)
        samples.withUnsafeBufferPointer {
            drain.ring.write($0.baseAddress!, count: 512)
            drain.ring.write($0.baseAddress!.advanced(by: 512), count: 370)
        }
        drain.start(frames: frames, levels: Broadcast())
        defer { drain.stop() }
        let first = try await withTimeout(seconds: 2, onTimeout: { URLError(.timedOut) }) {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next()
        }
        #expect(first?.durationMS == 20)
        #expect(first?.samples.count == 960)
        drain.stop()
        samples.withUnsafeBufferPointer { drain.ring.write($0.baseAddress!, count: $0.count) }
        #expect(drain.ring.count == 0)
    }
}
