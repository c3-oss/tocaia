import Foundation
import Testing
@testable import TocaiaCore

@Suite("WAVReader")
struct WAVReaderTests {
    @Test("decode round-trips PCM produced by WAVWriter at 24kHz mono S16LE")
    func roundTripsMonoPCM() throws {
        let samples = makePCM(sampleCount: 24_000, generator: { i in
            Int16(sin(Double(i) * 0.05) * 10_000)
        })
        let encoded = WAVWriter.encode(pcm: samples, sampleRate: 24_000, channels: 1, bitsPerSample: 16)
        let decoded = try WAVReader.decode(encoded)
        #expect(decoded.sampleRate == 24_000)
        #expect(decoded.channels == 1)
        #expect(decoded.bitsPerSample == 16)
        #expect(decoded.pcm == samples)
    }

    @Test("decode rejects empty waveforms")
    func rejectsEmptyPCM() {
        let data = WAVWriter.encode(pcm: Data(), sampleRate: 24_000, channels: 1)
        #expect(throws: WAVReaderError.missingData) { try WAVReader.decode(data) }
    }

    @Test("decode rejects incomplete sample frames")
    func rejectsPartialFrames() {
        let mono = WAVWriter.encode(pcm: Data(count: 3), sampleRate: 24_000, channels: 1)
        let stereo = WAVWriter.encode(pcm: Data(count: 6), sampleRate: 24_000, channels: 2)
        #expect(throws: WAVReaderError.truncated) { _ = try WAVReader.decode(mono) }
        #expect(throws: WAVReaderError.truncated) { _ = try WAVReader.decode(stereo) }
    }

    @Test("decode rejects non-RIFF input")
    func rejectsNonRIFF() {
        let bogus = Data("NOPE".utf8)
        #expect(throws: WAVReaderError.self) {
            _ = try WAVReader.decode(bogus + Data(count: 40))
        }
    }

    @Test("decode rejects sample rates other than 24kHz")
    func rejectsWrongSampleRate() {
        let samples = makePCM(sampleCount: 48_000, generator: { _ in 100 })
        let encoded = WAVWriter.encode(pcm: samples, sampleRate: 48_000, channels: 1, bitsPerSample: 16)
        var thrown: Error?
        do { _ = try WAVReader.decode(encoded) } catch { thrown = error }
        guard let err = thrown as? WAVReaderError else {
            Issue.record("expected WAVReaderError, got \(String(describing: thrown))")
            return
        }
        if case .unsupportedSampleRate(let rate) = err {
            #expect(rate == 48_000)
        } else {
            Issue.record("expected unsupportedSampleRate, got \(err)")
        }
    }

    @Test("decode mixes stereo to mono")
    func mixesStereoToMono() throws {
        var stereo = Data()
        let sampleCount = 1_000
        for i in 0..<sampleCount {
            let l = Int16(i % 2 == 0 ? 2_000 : -2_000)
            let r = Int16(i % 2 == 0 ? -2_000 : 2_000)
            appendInt16LE(l, to: &stereo)
            appendInt16LE(r, to: &stereo)
        }
        let encoded = WAVWriter.encode(pcm: stereo, sampleRate: 24_000, channels: 2, bitsPerSample: 16)
        let decoded = try WAVReader.decode(encoded)
        #expect(decoded.channels == 1)
        #expect(decoded.pcm.count == sampleCount * 2)
        decoded.pcm.withUnsafeBytes { raw in
            let buf = raw.bindMemory(to: Int16.self)
            for sample in buf {
                #expect(sample == 0)
            }
        }
    }

    @Test("decode rejects 8-bit PCM")
    func rejectsWrongBitDepth() {
        var manual = Data()
        manual.append(contentsOf: Array("RIFF".utf8))
        manual.append(contentsOf: uint32LE(36))
        manual.append(contentsOf: Array("WAVE".utf8))
        manual.append(contentsOf: Array("fmt ".utf8))
        manual.append(contentsOf: uint32LE(16))
        manual.append(contentsOf: uint16LE(1))
        manual.append(contentsOf: uint16LE(1))
        manual.append(contentsOf: uint32LE(24_000))
        manual.append(contentsOf: uint32LE(24_000))
        manual.append(contentsOf: uint16LE(1))
        manual.append(contentsOf: uint16LE(8))
        manual.append(contentsOf: Array("data".utf8))
        manual.append(contentsOf: uint32LE(0))

        var thrown: Error?
        do { _ = try WAVReader.decode(manual) } catch { thrown = error }
        guard let err = thrown as? WAVReaderError else {
            Issue.record("expected WAVReaderError, got \(String(describing: thrown))")
            return
        }
        if case .unsupportedBitsPerSample(let v) = err {
            #expect(v == 8)
        } else {
            Issue.record("expected unsupportedBitsPerSample, got \(err)")
        }
    }

    private func makePCM(sampleCount: Int, generator: (Int) -> Int16) -> Data {
        var data = Data(capacity: sampleCount * 2)
        for i in 0..<sampleCount {
            appendInt16LE(generator(i), to: &data)
        }
        return data
    }

    private func appendInt16LE(_ value: Int16, to data: inout Data) {
        let bits = UInt16(bitPattern: value)
        data.append(UInt8(bits & 0xff))
        data.append(UInt8((bits >> 8) & 0xff))
    }

    private func uint16LE(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xff), UInt8((value >> 8) & 0xff)]
    }

    private func uint32LE(_ value: UInt32) -> [UInt8] {
        [
            UInt8(value & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 24) & 0xff),
        ]
    }
}
