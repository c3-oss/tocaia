import Foundation
import os

public enum SystemAudioDiag {
    private static let enabled: Bool =
        ProcessInfo.processInfo.environment["TOCAIA_AUDIO_DEBUG"] == "1"
        || UserDefaults.standard.bool(forKey: "TOCAIA_AUDIO_DEBUG")
    private static let logger = Logger(subsystem: "app.tocaia.Tocaia", category: "SystemAudio")
    private static let peak = OSAllocatedUnfairLock(initialState: Peak())

    private struct Peak {
        var lastReport: Date = .distantPast
        var level: Float = 0
    }

    public static func log(_ message: String) {
        guard enabled else { return }
        logger.notice("\(message, privacy: .public)")
    }

    public static func tickRMS(_ rms: Float, sampleCount: Int, droppedSamples: Int = 0) {
        guard enabled else { return }
        let peak = Self.peak.withLock { state -> Float? in
            state.level = max(state.level, rms)
            let now = Date()
            guard now.timeIntervalSince(state.lastReport) >= 1 else { return nil }
            defer { state = Peak(lastReport: now) }
            return state.level
        }
        if let peak {
            log("rms 1s peak=\(String(format: "%.4f", peak)) sampleCount=\(sampleCount) dropped=\(droppedSamples)")
        }
    }
}
