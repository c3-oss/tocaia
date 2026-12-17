@preconcurrency import AVFoundation
import Foundation
import os

final class AudioFrameDrain: @unchecked Sendable {
    let ring: Float32RingBuffer
    let rate: Double
    private let input: AVAudioPCMBuffer
    private let output: AVAudioPCMBuffer
    private let converter: TocaiaAudioConverter
    private let publishing = OSAllocatedUnfairLock(initialState: false)
    private var task: Task<Void, Never>?

    init(rate: Double) throws {
        guard rate.isFinite, (8_000...384_000).contains(rate),
              let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let converter = TocaiaAudioConverter(inputFormat: format),
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * 0.020)),
              let output = AVAudioPCMBuffer(
                pcmFormat: converter.outputFormat,
                frameCapacity: AVAudioFrameCount(TocaiaAudioFormat.realtimeFrameSize)
              ) else { throw AudioCaptureError.converterUnavailable }
        self.rate = rate
        self.ring = Float32RingBuffer(capacity: Int(rate * 2))
        self.input = input
        self.output = output
        self.converter = converter
        input.frameLength = input.frameCapacity
    }

    func start(frames: Broadcast<PCMFrame>, levels: Broadcast<Float>, system: Bool = false) {
        publishing.withLock { $0 = true }
        task = Task.detached(priority: .userInitiated) { [self] in
            while !Task.isCancelled {
                if !drainOne(frames: frames, levels: levels, system: system) {
                    try? await Task.sleep(for: .milliseconds(5))
                }
            }
        }
    }

    func stop() {
        ring.close()
        publishing.withLock { $0 = false }
        task?.cancel()
        task = nil
    }

    private func drainOne(frames: Broadcast<PCMFrame>, levels: Broadcast<Float>, system: Bool) -> Bool {
        let native = UnsafeMutableBufferPointer(start: input.floatChannelData![0], count: Int(input.frameLength))
        guard ring.read(into: native) > 0 else { return false }
        let rawRMS = RMSCalculator.rms(UnsafeBufferPointer(native))
        if system { SystemAudioDiag.tickRMS(rawRMS, sampleCount: native.count, droppedSamples: ring.droppedSampleCount) }
        guard converter.convert(input, into: output) else { return false }
        let count = Int(output.frameLength)
        let bytes = Data(bytes: output.int16ChannelData![0], count: count * TocaiaAudioFormat.realtimeBytesPerFrame)
        publishing.withLock { active in
            guard active else { return }
            levels.send(RMSCalculator.displayLevel(from: rawRMS))
            frames.send(PCMFrame(samples: bytes, frameCount: count))
        }
        return true
    }
}
