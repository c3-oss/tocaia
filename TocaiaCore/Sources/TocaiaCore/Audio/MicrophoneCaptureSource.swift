import Foundation
@preconcurrency import AVFoundation
import os

public final class MicrophoneCaptureSource: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = OSAllocatedUnfairLock()
    private var drain: AudioFrameDrain?
    private var paused = false
    private var generation = 0

    public let framesBroadcast = Broadcast<PCMFrame>()
    public let levelsBroadcast = Broadcast<Float>()

    public init() {}

    deinit { deactivate(pausing: false) }

    public var nativeSampleRate: Double {
        lock.withLock { drain?.rate ?? 0 }
    }

    public var deviceLabel: String {
        let rate = nativeSampleRate
        return rate > 0 ? "Microphone · \(Int(rate)) Hz" : "Microphone"
    }

    public func start() async throws {
        let request = lock.withLock { generation }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw AudioCaptureError.microphoneDenied
        }
        try lock.withLock {
            guard request == generation, !Task.isCancelled else { throw CancellationError() }
            try activate()
        }
    }

    func startAuthorized() throws {
        try lock.withLock { try activate() }
    }

    private func activate() throws {
        guard drain == nil else { return }
        let node = engine.inputNode
        let hardware = node.inputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0 else { throw AudioCaptureError.noInputFormat }
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              format.commonFormat == .pcmFormatFloat32 else { throw AudioCaptureError.noInputFormat }
        let drain = try AudioFrameDrain(rate: format.sampleRate)
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { [ring = drain.ring] buffer, _ in
            ring.write(buffer.audioBufferList)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            node.removeTap(onBus: 0)
            engine.stop()
            throw AudioCaptureError.engineFailed(error.localizedDescription)
        }
        self.drain = drain
        paused = false
        drain.start(frames: framesBroadcast, levels: levelsBroadcast)
    }

    public func stop() async {
        deactivate(pausing: false)
    }

    func deactivate(pausing: Bool) {
        lock.withLock {
            generation &+= 1
            paused = pausing && (paused || drain != nil)
            guard let drain else { return }
            drain.stop()
            self.drain = nil
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    public func pause() {
        deactivate(pausing: true)
    }

    @discardableResult
    public func resume() -> Bool {
        lock.withLock {
            guard paused else { return drain != nil }
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return false }
            do {
                try activate()
                return true
            } catch {
                return false
            }
        }
    }

    public func frames() -> AsyncStream<PCMFrame> { framesBroadcast.subscribe(bufferingPolicy: .bufferingNewest(80)) }
    public func levels() -> AsyncStream<Float> { levelsBroadcast.subscribe(bufferingPolicy: .bufferingNewest(1)) }
}
