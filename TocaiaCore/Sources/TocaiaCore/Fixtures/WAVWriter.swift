import Foundation

public enum WAVWriter {
    public static func encode(pcm: Data, sampleRate: Int, channels: Int = 1, bitsPerSample: Int = 16) -> Data {
        let byteRate = sampleRate * channels * bitsPerSample / 8
        let blockAlign = channels * bitsPerSample / 8
        let dataSize = UInt32(pcm.count)
        let chunkSize = 36 + dataSize

        var header = Data()
        header.append(contentsOf: Array("RIFF".utf8))
        header.append(contentsOf: uint32LE(chunkSize))
        header.append(contentsOf: Array("WAVE".utf8))

        header.append(contentsOf: Array("fmt ".utf8))
        header.append(contentsOf: uint32LE(16))
        header.append(contentsOf: uint16LE(1))
        header.append(contentsOf: uint16LE(UInt16(channels)))
        header.append(contentsOf: uint32LE(UInt32(sampleRate)))
        header.append(contentsOf: uint32LE(UInt32(byteRate)))
        header.append(contentsOf: uint16LE(UInt16(blockAlign)))
        header.append(contentsOf: uint16LE(UInt16(bitsPerSample)))

        header.append(contentsOf: Array("data".utf8))
        header.append(contentsOf: uint32LE(dataSize))
        header.append(pcm)
        return header
    }

    private static func uint16LE(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xff), UInt8((value >> 8) & 0xff)]
    }

    private static func uint32LE(_ value: UInt32) -> [UInt8] {
        [
            UInt8(value & 0xff),
            UInt8((value >> 8) & 0xff),
            UInt8((value >> 16) & 0xff),
            UInt8((value >> 24) & 0xff),
        ]
    }
}
