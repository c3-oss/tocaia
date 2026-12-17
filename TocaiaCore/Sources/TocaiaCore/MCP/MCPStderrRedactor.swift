import Foundation

public enum MCPStderrRedactor {
    private static let secrets = [
        #"(?i)(?:sk-|xai-)[A-Za-z0-9_-]{16,}"#,
        #"(?i)\b(?:Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+"#,
        #"(?i)(?:access[_-]?token|refresh[_-]?token|api[_-]?key|client[_-]?secret|password)["']?\s*[:=]\s*["']?[^&\s"',;}]+"#,
        #"xox[abrs]-[A-Za-z0-9-]{10,}"#,
        #"(?:gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}"#,
        #"AKIA[0-9A-Z]{16}"#,
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    private static let userPath = try? NSRegularExpression(pattern: #"/Users/[^/ "']+"#)

    public static func redact(_ line: String) -> String {
        var s = line
        for regex in secrets {
            let range = NSRange(s.startIndex..., in: s)
            s = regex.stringByReplacingMatches(in: s, range: range, withTemplate: "<redacted>")
        }
        if let userPath {
            let range = NSRange(s.startIndex..., in: s)
            s = userPath.stringByReplacingMatches(in: s, range: range, withTemplate: "/Users/<user>")
        }
        return s.count > 200 ? String(s.prefix(200)) + "…" : s
    }
}
