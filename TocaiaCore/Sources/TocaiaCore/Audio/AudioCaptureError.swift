import Foundation

public enum AudioCaptureError: Error, Sendable, CustomStringConvertible {
    case microphoneDenied
    case microphoneUnavailable
    case systemAudioDenied
    case engineFailed(String)
    case noInputFormat
    case converterUnavailable
    case processTapFailed(OSStatus)
    case aggregateDeviceFailed(OSStatus)
    case ioProcFailed(OSStatus)
    case alreadyRunning
    case notRunning

    public var description: String {
        switch self {
        case .microphoneDenied: return "Microphone access denied."
        case .microphoneUnavailable: return "Microphone unavailable."
        case .systemAudioDenied: return "System audio recording denied."
        case .engineFailed(let s): return "Audio engine failed: \(s)"
        case .noInputFormat: return "No input audio format available."
        case .converterUnavailable: return "Audio converter could not be initialized."
        case .processTapFailed(let s): return "Core Audio process tap failed (\(s))."
        case .aggregateDeviceFailed(let s): return "Aggregate device creation failed (\(s))."
        case .ioProcFailed(let s): return "IOProc setup failed (\(s))."
        case .alreadyRunning: return "Capture is already running."
        case .notRunning: return "Capture is not running."
        }
    }
}
