import Foundation

public enum LinkExtractor {
    public static func urls(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..., in: text)
        let matches = detector.matches(in: text, options: [], range: range)
        var seen = Set<String>()
        var ordered: [URL] = []
        for match in matches {
            guard let url = match.url else { continue }
            let key = url.absoluteString
            if seen.insert(key).inserted {
                ordered.append(url)
            }
        }
        return ordered
    }

    public static func mention(
        from url: URL,
        sourceLabel: String
    ) -> LinkMention {
        let host = url.host?.lowercased() ?? ""
        let origin: SuggestionOrigin
        if host.contains("github.com") {
            origin = .github
        } else if host.contains("gitlab") {
            origin = .gitlab
        } else if host.contains("atlassian.net") || host.contains("jira") {
            origin = .jira
        } else if url.pathExtension.lowercased() == "md" {
            origin = .markdown
        } else {
            origin = .document
        }
        let title = url.lastPathComponent.isEmpty ? host : url.lastPathComponent
        return LinkMention(
            id: UUID(),
            origin: origin,
            title: title.isEmpty ? url.absoluteString : title,
            subtitle: sourceLabel,
            url: url
        )
    }
}
