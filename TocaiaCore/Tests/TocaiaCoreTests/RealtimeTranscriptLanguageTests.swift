import Foundation
import Testing
@testable import TocaiaCore

@Suite("RealtimeTranscriptService language normalization")
struct RealtimeTranscriptLanguageTests {
    @Test("strips BCP-47 region suffix to ISO 639-1")
    func stripsRegion() {
        #expect(RealtimeTranscriptService.normalizeSTTLanguage("pt-BR") == "pt")
        #expect(RealtimeTranscriptService.normalizeSTTLanguage("en-US") == "en")
        #expect(RealtimeTranscriptService.normalizeSTTLanguage("zh_CN") == "zh")
    }

    @Test("lowercases primary subtag")
    func lowercases() {
        #expect(RealtimeTranscriptService.normalizeSTTLanguage("PT") == "pt")
        #expect(RealtimeTranscriptService.normalizeSTTLanguage("EN-gb") == "en")
    }

    @Test("plain primary subtag round-trips")
    func plainCodesUntouched() {
        #expect(RealtimeTranscriptService.normalizeSTTLanguage("pt") == "pt")
        #expect(RealtimeTranscriptService.normalizeSTTLanguage("en") == "en")
    }

    @Test("trims surrounding whitespace")
    func trimsWhitespace() {
        #expect(RealtimeTranscriptService.normalizeSTTLanguage("  pt-BR  ") == "pt")
    }
}
