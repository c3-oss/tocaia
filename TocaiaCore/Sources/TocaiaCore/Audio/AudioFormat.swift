import Foundation
import AVFoundation

public enum TocaiaAudioFormat {
    public static let realtimeSampleRate: Double = 24_000
    public static let realtimeChannels: AVAudioChannelCount = 1
    public static let realtimeBitsPerSample = 16
    public static let realtimeBytesPerFrame = 2
    public static let realtimeFrameSize: Int = 480

    public static func realtime() -> AVAudioFormat {
        AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: realtimeSampleRate,
            channels: realtimeChannels,
            interleaved: true
        )!
    }
}
