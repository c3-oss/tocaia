import Foundation

public enum AudioSourceKind: String, Sendable, Codable, Hashable, CaseIterable {
    case microphone
    case system
}

public struct AudioSource: Identifiable, Sendable, Hashable, Codable {
    public let id: String
    public let kind: AudioSourceKind
    public let label: String
    public let deviceName: String

    public init(id: String, kind: AudioSourceKind, label: String, deviceName: String) {
        self.id = id
        self.kind = kind
        self.label = label
        self.deviceName = deviceName
    }
}
