import Foundation

public enum WAVReader {
    public struct Decoded: Sendable, Equatable {
        public let pcm: Data
        public let sampleRate: Int
        public let channels: Int
        public let bitsPerSample: Int
    }

    public static func decode(_ data: Data) throws -> Decoded {
        guard data.count >= 44 else { throw WAVReaderError.truncated }

        guard chunkID(data, at: 0) == "RIFF" else { throw WAVReaderError.notRIFF }
        guard chunkID(data, at: 8) == "WAVE" else { throw WAVReaderError.notWAVE }

        var fmt: FormatChunk?
        var pcm: Data?
        var cursor = 12

        while cursor + 8 <= data.count {
            let id = chunkID(data, at: cursor)
            let size = Int(uint32LE(data, at: cursor + 4))
            let bodyStart = cursor + 8
            let bodyEnd = bodyStart + size
            guard bodyEnd <= data.count else { throw WAVReaderError.truncated }

            switch id {
            case "fmt ":
                fmt = try parseFormat(data, at: bodyStart, size: size)
            case "data":
                pcm = data.subdata(in: bodyStart..<bodyEnd)
            default:
                break
            }

            cursor = bodyEnd + (size % 2)
        }

        guard let format = fmt else { throw WAVReaderError.missingFormat }
        guard var samples = pcm else { throw WAVReaderError.missingData }

        guard format.audioFormat == 1 else { throw WAVReaderError.unsupportedAudioFormat(format.audioFormat) }
        guard format.bitsPerSample == 16 else { throw WAVReaderError.unsupportedBitsPerSample(format.bitsPerSample) }
        guard format.sampleRate == 24_000 else {
            throw WAVReaderError.unsupportedSampleRate(format.sampleRate)
        }
        guard format.channels == 1 || format.channels == 2 else {
            throw WAVReaderError.unsupportedChannelCount(format.channels)
        }

        guard !samples.isEmpty else { throw WAVReaderError.missingData }
        guard samples.count.isMultiple(of: format.channels * 2) else { throw WAVReaderError.truncated }

        if format.channels == 2 {
            samples = mixStereoToMono(samples)
        }

        return Decoded(
            pcm: samples,
            sampleRate: 24_000,
            channels: 1,
            bitsPerSample: 16
        )
    }

    public static func decode(contentsOf url: URL) throws -> Decoded {
        let bytes = try Data(contentsOf: url)
        return try decode(bytes)
    }

    private struct FormatChunk {
        let audioFormat: Int
        let channels: Int
        let sampleRate: Int
        let bitsPerSample: Int
    }

    private static func parseFormat(_ data: Data, at offset: Int, size: Int) throws -> FormatChunk {
        guard size >= 16 else { throw WAVReaderError.malformedFormat }
        let audioFormat = Int(uint16LE(data, at: offset))
        let channels = Int(uint16LE(data, at: offset + 2))
        let sampleRate = Int(uint32LE(data, at: offset + 4))
        let bitsPerSample = Int(uint16LE(data, at: offset + 14))
        return FormatChunk(
            audioFormat: audioFormat,
            channels: channels,
            sampleRate: sampleRate,
            bitsPerSample: bitsPerSample
        )
    }

    private static func mixStereoToMono(_ stereo: Data) -> Data {
        let sampleCount = stereo.count / 4
        var mono = Data(count: sampleCount * 2)
        stereo.withUnsafeBytes { stereoRaw in
            mono.withUnsafeMutableBytes { monoRaw in
                let src = stereoRaw.bindMemory(to: Int16.self)
                let dst = monoRaw.bindMemory(to: Int16.self)
                for i in 0..<sampleCount {
                    let left = Int32(src[i * 2])
                    let right = Int32(src[i * 2 + 1])
                    dst[i] = Int16((left + right) / 2)
                }
            }
        }
        return mono
    }

    private static func chunkID(_ data: Data, at offset: Int) -> String {
        guard offset + 4 <= data.count else { return "" }
        let bytes = data.subdata(in: offset..<(offset + 4))
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func uint16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func uint32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}

public enum WAVReaderError: Error, CustomStringConvertible, Equatable {
    case truncated
    case notRIFF
    case notWAVE
    case missingFormat
    case missingData
    case malformedFormat
    case unsupportedAudioFormat(Int)
    case unsupportedBitsPerSample(Int)
    case unsupportedSampleRate(Int)
    case unsupportedChannelCount(Int)

    public var description: String {
        switch self {
        case .truncated: return "WAV data is truncated"
        case .notRIFF: return "input does not start with 'RIFF'"
        case .notWAVE: return "input is not a WAVE file"
        case .missingFormat: return "WAVE missing 'fmt ' chunk"
        case .missingData: return "WAVE missing 'data' chunk"
        case .malformedFormat: return "'fmt ' chunk is too small"
        case .unsupportedAudioFormat(let v):
            return "unsupported audioFormat=\(v); expected 1 (PCM). Regenerate via `tocaiactl fixtures generate-audio`."
        case .unsupportedBitsPerSample(let v):
            return "unsupported bitsPerSample=\(v); expected 16."
        case .unsupportedSampleRate(let v):
            return "unsupported sampleRate=\(v); expected 24000 Hz. Regenerate via `tocaiactl fixtures generate-audio` (no resampler available)."
        case .unsupportedChannelCount(let v):
            return "unsupported channels=\(v); expected 1 (mono) or 2 (stereo, will be downmixed)."
        }
    }
}
