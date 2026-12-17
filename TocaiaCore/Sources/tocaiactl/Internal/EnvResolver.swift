import Foundation

enum EnvKey {
    static let openAIKey       = "TOCAIA_OPENAI_API_KEY"
    static let llmKey          = "TOCAIA_LLM_API_KEY"
    static let llmBaseURL      = "TOCAIA_LLM_BASE_URL"
    static let llmModel        = "TOCAIA_LLM_MODEL"
    static let ttsBaseURL      = "TOCAIA_TTS_BASE_URL"
    static let ttsModel        = "TOCAIA_TTS_MODEL"
    static let probeMaxIter    = "TOCAIA_PROBE_MAX_ITER"
}

enum EnvResolver {
    static func resolveInt(flag: Int?, env: String, default defaultValue: Int) -> Int {
        if let flag { return flag }
        if let raw = ProcessInfo.processInfo.environment[env], let parsed = Int(raw) {
            return parsed
        }
        return defaultValue
    }
}

extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
