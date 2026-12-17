import Foundation
@preconcurrency import AVFoundation
import CoreGraphics
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif
import os

public final class LivePermissionStore: PermissionStore, @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var cachedSystemAudio: PermissionGrant = .undetermined
    private let settingsOpener: any SystemSettingsOpener
    private let defaults: UserDefaults
    private static let screenCaptureRequestedKey = "tocaia.permissions.screenCapture.requested"
    private static let systemAudioGrantKey = "tocaia.permissions.systemAudio.grant"
    public static let onboardingCompletedKey = "tocaia.onboarding.completed"

    public init(
        settingsOpener: any SystemSettingsOpener = NoopSystemSettingsOpener(),
        defaults: UserDefaults = .standard
    ) {
        self.settingsOpener = settingsOpener
        self.defaults = defaults
        if let raw = defaults.string(forKey: Self.systemAudioGrantKey),
           let stored = PermissionGrant(rawValue: raw) {
            lock.withLock { cachedSystemAudio = stored }
        }
    }

    public var statuses: [PermissionStatus] {
        get async {
            [
                PermissionStatus(kind: .microphone, grant: microphoneGrant()),
                PermissionStatus(kind: .systemAudio, grant: cachedSystemAudioGrant()),
                PermissionStatus(kind: .screenCapture, grant: await screenCaptureGrant()),
            ]
        }
    }

    public var needsOnboarding: Bool {
        get async {
            // Persistent flag checked first: clean recompile resets the in-memory cache, which would otherwise re-trigger onboarding.
            if defaults.bool(forKey: Self.onboardingCompletedKey) {
                return false
            }
            return microphoneGrant() != .granted || cachedSystemAudioGrant() == .undetermined
        }
    }

    public func markOnboardingCompleted() {
        defaults.set(true, forKey: Self.onboardingCompletedKey)
    }

    public func request(_ kind: PermissionKind) async -> PermissionGrant {
        switch kind {
        case .microphone:
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            return granted ? .granted : .denied
        case .systemAudio:
            return await probeSystemAudio()
        case .screenCapture:
            defaults.set(true, forKey: Self.screenCaptureRequestedKey)
            let granted = CGRequestScreenCaptureAccess()
            return granted ? .granted : .denied
        }
    }

    public func refresh() async {
        _ = await probeSystemAudio()
    }

    public func openSystemSettings(for kind: PermissionKind) {
        settingsOpener.open(kind)
    }

    private func microphoneGrant() -> PermissionGrant {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .undetermined
        @unknown default: return .undetermined
        }
    }

    private func screenCaptureGrant() async -> PermissionGrant {
        if CGPreflightScreenCaptureAccess() { return .granted }
        guard defaults.bool(forKey: Self.screenCaptureRequestedKey) else {
            return .undetermined
        }
        return await probeScreenCapture()
    }

    private func probeScreenCapture() async -> PermissionGrant {
        #if canImport(ScreenCaptureKit)
        do {
            _ = try await SCShareableContent.current
            return .granted
        } catch {
            return .denied
        }
        #else
        return .denied
        #endif
    }

    private func cachedSystemAudioGrant() -> PermissionGrant {
        lock.withLock { cachedSystemAudio }
    }

    private func probeSystemAudio() async -> PermissionGrant {
        let result: PermissionGrant = await Task.detached(priority: .userInitiated) {
            do {
                let ownPid = try CoreAudioTapBridge.currentProcessObjectID()
                let tap = try CoreAudioTapBridge.createGlobalTap(excluding: [ownPid])
                CoreAudioTapBridge.destroyTap(tap)
                return .granted
            } catch {
                return .denied
            }
        }.value
        lock.withLock { cachedSystemAudio = result }
        // Persisted so the next launch can skip re-running the tap probe when deciding onboarding.
        defaults.set(result.rawValue, forKey: Self.systemAudioGrantKey)
        return result
    }
}
