import Foundation
@preconcurrency import AVFoundation

public final class TocaiaAudioConverter: @unchecked Sendable {
    public let inputFormat: AVAudioFormat
    public let outputFormat: AVAudioFormat
    private let converter: AVAudioConverter

    public init?(inputFormat: AVAudioFormat) {
        self.inputFormat = inputFormat
        self.outputFormat = TocaiaAudioFormat.realtime()
        guard let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
            return nil
        }
        converter.primeMethod = .none
        self.converter = converter
    }

    public func convert(_ input: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let ratio = outputFormat.sampleRate / inputFormat.sampleRate
        let outputFrameCapacity = AVAudioFrameCount(Double(input.frameLength) * ratio + 16)
        guard let output = AVAudioPCMBuffer(
            pcmFormat: outputFormat,
            frameCapacity: outputFrameCapacity
        ) else { return nil }

        return convert(input, into: output) ? output : nil
    }

    func convert(_ input: AVAudioPCMBuffer, into output: AVAudioPCMBuffer) -> Bool {
        let state = ConversionInputState(buffer: input)
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            state.next(outStatus)
        }
        return status != .error && output.frameLength > 0
    }
}

private final class ConversionInputState: @unchecked Sendable {
    private var consumed = false
    private let buffer: AVAudioPCMBuffer

    init(buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func next(_ outStatus: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        if consumed {
            outStatus.pointee = .noDataNow
            return nil
        }
        consumed = true
        outStatus.pointee = .haveData
        return buffer
    }
}

public enum Float32ToInt16 {
    public static func convert(_ samples: [Float], sourceSampleRate: Double) -> Data {
        guard !samples.isEmpty,
              sourceSampleRate.isFinite, sourceSampleRate > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: sourceSampleRate, channels: 1),
              let converter = TocaiaAudioConverter(inputFormat: format),
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = input.floatChannelData?[0] else { return Data() }
        input.frameLength = input.frameCapacity
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: $0.count) }
        guard let output = converter.convert(input), let pcm = output.int16ChannelData?[0] else { return Data() }
        return Data(bytes: pcm, count: Int(output.frameLength) * 2)
    }
}
