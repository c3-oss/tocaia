import Testing
@testable import TocaiaCore

@Suite("ScreenshotTriggerDetector")
struct ScreenshotTriggerDetectorTests {
    @Test("matches an English screen-context phrase")
    func matchesEnglish() {
        let phrase = ScreenshotTriggerDetector.match(in: "See my screen? This is the XPTO architecture")
        #expect(phrase != nil)
        #expect(phrase == "see my screen")
    }

    @Test("matches a Portuguese screen-context phrase")
    func matchesPortuguese() {
        let phrase = ScreenshotTriggerDetector.match(in: "Olha esse diagrama aqui")
        #expect(phrase != nil)
    }

    @Test("does not match unrelated transcript text")
    func doesNotMatchUnrelatedText() {
        let phrase = ScreenshotTriggerDetector.match(in: "We need to revisit the data retention policy.")
        #expect(phrase == nil)
    }

    @Test("ignores case")
    func ignoresCase() {
        let phrase = ScreenshotTriggerDetector.match(in: "SEE MY SCREEN")
        #expect(phrase == "see my screen")
    }

    @Test(arguments: [
        "Escolha esse horário.",
        "I foresee this being an issue.",
        "Look at thisweek's agenda.",
        "This designer is available.",
        "Reveja minha tela.",
        "Vou rever esse desenho2."
    ])
    func requiresWholeWords(_ text: String) {
        #expect(ScreenshotTriggerDetector.match(in: text) == nil)
    }

    @Test func normalizesSpokenText() {
        #expect(ScreenshotTriggerDetector.match(in: "Você VÊ, minha\ntela?") == "vê minha tela")
        #expect(ScreenshotTriggerDetector.match(in: "Ve minha tela!") == "vê minha tela")
        #expect(ScreenshotTriggerDetector.match(in: "Tô mostrando...") == "to mostrando")
        #expect(ScreenshotTriggerDetector.match(in: "I’m showing the chart.") == "i'm showing")
        #expect(ScreenshotTriggerDetector.match(in: "Can you see  my  screen?") == "see my screen")
    }
}
