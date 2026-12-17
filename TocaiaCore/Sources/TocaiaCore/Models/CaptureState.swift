import Foundation

public enum CaptureState: String, Sendable, CaseIterable, Codable, Hashable {
    case idle
    case listening
    case processing
    case suggestionAvailable
    case paused
}
