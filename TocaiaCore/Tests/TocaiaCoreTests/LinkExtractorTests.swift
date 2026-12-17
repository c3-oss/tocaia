import Testing
import Foundation
@testable import TocaiaCore

@Suite("LinkExtractor")
struct LinkExtractorTests {
    @Test("extracts URLs from prose")
    func extractsURLs() {
        let urls = LinkExtractor.urls(in: "Check https://github.com/c3-oss/tocaia and then https://example.com")
        #expect(urls.count == 2)
        #expect(urls.first?.host == "github.com")
        #expect(urls.last?.host == "example.com")
    }

    @Test("de-duplicates repeated URLs")
    func deduplicates() {
        let urls = LinkExtractor.urls(in: "https://x.io https://x.io and https://x.io")
        #expect(urls.count == 1)
    }

    @Test("returns empty for prose without URLs")
    func empty() {
        #expect(LinkExtractor.urls(in: "Nothing to see here.").isEmpty)
    }

    @Test("maps github URL to .github origin")
    func mentionMappingGitHub() {
        let url = URL(string: "https://github.com/c3-oss/tocaia/pull/482")!
        let mention = LinkExtractor.mention(from: url, sourceLabel: "transcript")
        #expect(mention.origin == .github)
        #expect(mention.subtitle == "transcript")
        #expect(mention.url == url)
    }

    @Test("falls back to .document for unknown hosts")
    func mentionFallback() {
        let url = URL(string: "https://example.com/foo")!
        let mention = LinkExtractor.mention(from: url, sourceLabel: "MCP · fs.list")
        #expect(mention.origin == .document)
    }
}
