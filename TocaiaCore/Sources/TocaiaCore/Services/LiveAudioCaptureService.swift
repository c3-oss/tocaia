import Foundation
@preconcurrency import AVFoundation
import os

struct LiveAudioHealth: Sendable {
    enum Phase: Sendable { case idle, listening, paused, failed }

    var phase: Phase = .idle
    var microphoneError: AudioCaptureError?
    var systemError: AudioCaptureError?
    var errors: [AudioCaptureError] { [microphoneError, systemError].compactMap { $0 } }

    static func activation(
        microphone: AudioCaptureError?,
        system: AudioCaptureError?,
        resuming: Bool
    ) -> Self {
        let success = microphone == nil || system == nil
        return Self(
            phase: success ? .listening : (resuming ? .paused : .failed),
            microphoneError: microphone,
            systemError: system
        )
    }
}

public actor LiveAudioCaptureService: AudioCaptureService {
    public nonisolated let microphone = MicrophoneCaptureSource()
    public nonisolated let systemAudio = SystemAudioCaptureSource()

    private nonisolated let health = OSAllocatedUnfairLock(initialState: LiveAudioHealth())
    private nonisolated let levelsBroadcast = Broadcast<AudioLevel>()
    private var levelTasks: [Task<Void, Never>] = []
    private var request: UUID?

    public init() {}

    deinit {
        levelTasks.forEach { $0.cancel() }
        microphone.deactivate(pausing: false)
        _ = systemAudio.deactivate(pausing: false)
    }

    public var sources: [AudioSource] {
        [
            AudioSource(id: "microphone", kind: .microphone, label: "Microphone (Input)", deviceName: microphone.deviceLabel),
            AudioSource(id: "system", kind: .system, label: "System Audio (Output)", deviceName: systemAudio.deviceLabel),
        ]
    }

    public nonisolated func levels() -> AsyncStream<AudioLevel> {
        levelsBroadcast.subscribe(bufferingPolicy: .bufferingNewest(2))
    }

    public func start() async throws {
        guard request == nil, currentHealth.phase != .listening, currentHealth.phase != .paused else { return }
        let token = UUID()
        request = token
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard request == token else { throw CancellationError() }
        request = nil
        try Task.checkCancellation()
        let result = activate(granted: granted, resuming: false)
        if result.phase == .failed {
            throw result.microphoneError ?? .microphoneUnavailable
        }
    }

    private func activate(granted: Bool, resuming: Bool) -> LiveAudioHealth {
        var micError: AudioCaptureError?
        var systemError: AudioCaptureError?
        do {
            guard granted else { throw AudioCaptureError.microphoneDenied }
            try microphone.startAuthorized()
        } catch {
            micError = error as? AudioCaptureError ?? .engineFailed(error.localizedDescription)
        }
        do {
            try systemAudio.startCapture()
        } catch {
            systemError = error as? AudioCaptureError ?? .engineFailed(error.localizedDescription)
        }

        let result = LiveAudioHealth.activation(microphone: micError, system: systemError, resuming: resuming)
        health.withLock { $0 = result }
        if micError == nil { relay(microphone.levels(), source: .microphone) }
        if systemError == nil { relay(systemAudio.levels(), source: .system) }
        return result
    }

    private func relay(_ stream: AsyncStream<Float>, source: AudioSourceKind) {
        levelTasks.append(Task.detached(priority: .utility) { [levelsBroadcast] in
            for await value in stream {
                guard !Task.isCancelled else { break }
                levelsBroadcast.send(AudioLevel(source: source, value: value))
            }
        })
    }

    public func pause() async {
        guard currentHealth.phase == .listening else { return }
        deactivate(pausing: true)
    }

    @discardableResult
    public func resume() async -> Bool {
        guard currentHealth.phase == .paused else { return currentHealth.phase == .listening }
        let granted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        return activate(granted: granted, resuming: true).phase == .listening
    }

    public func stop() async {
        request = nil
        deactivate(pausing: false)
    }

    private func deactivate(pausing: Bool) {
        levelTasks.forEach { $0.cancel() }
        levelTasks = []
        microphone.deactivate(pausing: pausing)
        let error = systemAudio.deactivate(pausing: pausing)
        health.withLock { $0 = LiveAudioHealth(phase: pausing ? .paused : .idle, systemError: error) }
        for kind in AudioSourceKind.allCases {
            levelsBroadcast.send(AudioLevel(source: kind, value: 0))
        }
    }

    nonisolated var currentHealth: LiveAudioHealth { health.withLock { $0 } }
    public nonisolated var lastStartupErrors: [AudioCaptureError] { currentHealth.errors }

    public nonisolated func microphoneFrames() -> AsyncStream<PCMFrame> { microphone.frames() }
    public nonisolated func systemAudioFrames() -> AsyncStream<PCMFrame> { systemAudio.frames() }
}
