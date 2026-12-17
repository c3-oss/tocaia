import Foundation

public protocol PermissionStore: AnyObject, Sendable {
    var statuses: [PermissionStatus] { get async }
    var needsOnboarding: Bool { get async }
    func request(_ kind: PermissionKind) async -> PermissionGrant
    func openSystemSettings(for kind: PermissionKind)
    func markOnboardingCompleted()
}

public extension PermissionStore {
    func markOnboardingCompleted() {}
}

public protocol SystemSettingsOpener: AnyObject, Sendable {
    func open(_ kind: PermissionKind)
}

public final class NoopSystemSettingsOpener: SystemSettingsOpener, @unchecked Sendable {
    public init() {}
    public func open(_ kind: PermissionKind) {}
}

public final class StubPermissionStore: PermissionStore, @unchecked Sendable {
    public init(needsOnboarding: Bool = false) {
        self._needsOnboarding = needsOnboarding
    }

    private let _needsOnboarding: Bool

    public var needsOnboarding: Bool {
        get async { _needsOnboarding }
    }

    public var statuses: [PermissionStatus] {
        get async {
            [
                PermissionStatus(kind: .microphone, grant: .granted),
                PermissionStatus(kind: .systemAudio, grant: .granted),
                PermissionStatus(kind: .screenCapture, grant: .undetermined),
            ]
        }
    }

    public func request(_ kind: PermissionKind) async -> PermissionGrant {
        .granted
    }

    public func openSystemSettings(for kind: PermissionKind) {}
}
