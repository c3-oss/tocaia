import Foundation

public enum PermissionKind: String, Sendable, Codable, Hashable, CaseIterable {
    case microphone
    case systemAudio
    case screenCapture
}

public enum PermissionGrant: String, Sendable, Codable, Hashable {
    case granted
    case denied
    case undetermined
    case restricted
}

public struct PermissionStatus: Identifiable, Sendable, Hashable, Codable {
    public var id: PermissionKind { kind }
    public let kind: PermissionKind
    public let grant: PermissionGrant

    public init(kind: PermissionKind, grant: PermissionGrant) {
        self.kind = kind
        self.grant = grant
    }
}
