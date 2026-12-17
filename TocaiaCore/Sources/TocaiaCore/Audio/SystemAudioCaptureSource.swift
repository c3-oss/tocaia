import Foundation
import CoreAudio
import AudioToolbox
import os

public final class SystemAudioCaptureSource: @unchecked Sendable {
    private struct Capture {
        let tap: AudioObjectID
        let aggregate: AudioDeviceID
        let proc: AudioDeviceIOProcID
        let drain: AudioFrameDrain
    }

    private let lock = OSAllocatedUnfairLock()
    private var capture: Capture?
    private var paused = false

    public let framesBroadcast = Broadcast<PCMFrame>()
    public let levelsBroadcast = Broadcast<Float>()

    public init() {}

    deinit { _ = deactivate(pausing: false) }

    public var deviceLabel: String {
        let rate = lock.withLock { capture?.drain.rate ?? 0 }
        return rate > 0 ? "System audio · \(Int(rate)) Hz" : "System audio (Core Audio)"
    }

    public func start() async throws {
        try startCapture()
    }

    func startCapture() throws {
        try lock.withLock { try activate() }
    }

    private func activate() throws {
        guard capture == nil else { return }
        let ownProcess = try CoreAudioTapBridge.currentProcessObjectID()
        let tap = try CoreAudioTapBridge.createGlobalTap(excluding: [ownProcess])
        defer {
            if capture == nil { CoreAudioTapBridge.destroyTap(tap) }
        }
        let format = try CoreAudioTapBridge.streamFormat(of: tap)
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32 else { throw AudioCaptureError.noInputFormat }
        let drain = try AudioFrameDrain(rate: format.mSampleRate)
        let uid = try CoreAudioTapBridge.tapUID(of: tap)
        let aggregate = try CoreAudioTapBridge.createAggregateDevice(wrappingTapUID: uid)
        defer {
            if capture == nil { CoreAudioTapBridge.destroyAggregateDevice(aggregate) }
        }

        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregate, nil) {
            [ring = drain.ring] _, input, _, _, _ in
            ring.write(input)
        }
        guard status == noErr, let procID else { throw AudioCaptureError.ioProcFailed(status) }
        let startStatus = AudioDeviceStart(aggregate, procID)
        guard startStatus == noErr else {
            _ = AudioDeviceDestroyIOProcID(aggregate, procID)
            throw AudioCaptureError.ioProcFailed(startStatus)
        }

        capture = Capture(tap: tap, aggregate: aggregate, proc: procID, drain: drain)
        paused = false
        drain.start(frames: framesBroadcast, levels: levelsBroadcast, system: true)
        SystemAudioDiag.log("System audio started at \(format.mSampleRate) Hz")
    }

    public func stop() async {
        _ = deactivate(pausing: false)
    }

    func deactivate(pausing: Bool) -> AudioCaptureError? {
        lock.withLock {
            paused = pausing && (paused || capture != nil)
            guard let capture else { return nil }
            capture.drain.stop()
            let stopStatus = AudioDeviceStop(capture.aggregate, capture.proc)
            let destroyStatus = AudioDeviceDestroyIOProcID(capture.aggregate, capture.proc)
            CoreAudioTapBridge.destroyAggregateDevice(capture.aggregate)
            CoreAudioTapBridge.destroyTap(capture.tap)
            self.capture = nil
            if stopStatus != noErr { return .ioProcFailed(stopStatus) }
            if destroyStatus != noErr { return .ioProcFailed(destroyStatus) }
            return nil
        }
    }

    public func pause() {
        _ = deactivate(pausing: true)
    }

    @discardableResult
    public func resume() -> Bool {
        lock.withLock {
            guard paused else { return capture != nil }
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
