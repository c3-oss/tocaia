import Foundation
import Testing
@testable import TocaiaCore

@Suite("Scenarios")
struct ScenariosTests {
    @Test("ScenarioIO round-trips the sample PT-BR scenario")
    func roundTrips() throws {
        let scenario = SampleScenarios.ptBRPricing()
        let data = try ScenarioIO.encode(scenario)
        let decoded = try ScenarioIO.decode(data)
        #expect(decoded == scenario)
    }

    @Test("evaluate marks transcript_contains satisfied when needle present (case-insensitive)")
    func evaluatePassesTranscriptContains() {
        let scenario = Scenario(
            id: "eval-pt",
            language: "pt-BR",
            script: MeetingScript(
                id: "eval-pt",
                language: "pt-BR",
                participants: [.init(name: "Ana")],
                turns: [.init(speaker: "Ana", text: "Vamos falar sobre Latência e rollout.")]
            ),
            expected: .init(
                transcriptContains: ["latência", "rollout"],
                suggestionsShouldInclude: [],
                minSuggestions: nil
            ),
            stubSuggestionTriggers: nil
        )
        let captured = [
            ScenarioReport.CapturedTranscript(
                speaker: "Ana",
                text: "Vamos falar sobre Latência e rollout.",
                elapsedSeconds: 1.0,
                isFinal: true
            )
        ]
        let results = ScenarioRunner.evaluate(scenario: scenario, transcript: captured, suggestions: [])
        let allPassed = results.filter { !$0.satisfied }.isEmpty
        #expect(allPassed)
    }

    @Test("evaluate reports failures for missing suggestion needles and min counts")
    func evaluateReportsFailures() {
        let scenario = Scenario(
            id: "eval-fail",
            language: "en-US",
            script: MeetingScript(
                id: "eval-fail",
                language: "en-US",
                participants: [.init(name: "Ana")],
                turns: [.init(speaker: "Ana", text: "Nothing relevant here.")]
            ),
            expected: .init(
                transcriptContains: ["latency"],
                suggestionsShouldInclude: ["budget"],
                minSuggestions: 1
            ),
            stubSuggestionTriggers: nil
        )
        let captured = [
            ScenarioReport.CapturedTranscript(
                speaker: "Ana", text: "latency", elapsedSeconds: 0.5, isFinal: false
            ),
            ScenarioReport.CapturedTranscript(
                speaker: "Ana",
                text: "Nothing relevant here.",
                elapsedSeconds: 1.0,
                isFinal: true
            )
        ]
        let results = ScenarioRunner.evaluate(scenario: scenario, transcript: captured, suggestions: [])
        let hasFailures = !results.filter { !$0.satisfied }.isEmpty
        #expect(hasFailures)
        let failingKinds = Set(results.filter { !$0.satisfied }.map(\.kind))
        #expect(failingKinds.contains("transcript_contains"))
        #expect(failingKinds.contains("suggestions_should_include"))
        #expect(failingKinds.contains("min_suggestions"))
    }

    @Test("A partial alone cannot satisfy a scenario with only a suggestion limit")
    func requiresSpeech() {
        let sample = SampleScenarios.enUSPostmortem()
        let scenario = Scenario(
            id: sample.id, language: sample.language, script: sample.script,
            expected: .init(maxSuggestions: 0)
        )
        let results = ScenarioRunner.evaluate(
            scenario: scenario,
            transcript: [.init(speaker: "Ana", text: "retry", elapsedSeconds: 1, isFinal: false)],
            suggestions: []
        )
        #expect(results.contains { $0.kind == "final_transcript" && !$0.satisfied })
    }

    @Test("AudioFixtureCache reuses generated artifacts on the second run")
    func cacheReusesArtifacts() async throws {
        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tocaia-scenario-work-\(UUID().uuidString)")
        let cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tocaia-scenario-cache-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: workDir)
            try? FileManager.default.removeItem(at: cacheDir)
        }
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        let cache = AudioFixtureCache(directory: cacheDir)
        let scenario = SampleScenarios.enUSPostmortem()
        let provider = StubTTSProvider()
        let entry = try cache.entry(for: scenario, providerID: provider.id, providerModel: provider.model)

        #expect(cache.exists(entry) == false)
        let generator = FixtureGenerator(provider: provider)
        let generated = try await generator.generate(script: scenario.script, outputDirectory: workDir)
        try cache.write(generated: generated, into: entry)
        #expect(cache.exists(entry))

        let entry2 = try cache.entry(for: scenario, providerID: provider.id, providerModel: provider.model)
        #expect(cache.exists(entry2))
        #expect(entry.audioURL == entry2.audioURL)
    }

    @Test("AudioFixtureCache key changes when script content changes")
    func cacheKeyChangesWithScript() {
        let a = SampleScenarios.ptBRPricing()
        var bScript = a.script
        bScript = MeetingScript(
            id: a.script.id,
            language: a.script.language,
            topic: a.script.topic,
            participants: a.script.participants,
            turns: a.script.turns + [.init(speaker: "Ana", text: "novo turno")],
            targetDurationSeconds: a.script.targetDurationSeconds,
            seed: a.script.seed
        )
        let b = Scenario(
            id: a.id,
            language: a.language,
            description: a.description,
            script: bScript,
            expected: a.expected,
            stubSuggestionTriggers: a.stubSuggestionTriggers
        )
        let keyA = AudioFixtureCache.cacheKey(scenario: a, providerID: "stub", providerModel: "deterministic-sine")
        let keyB = AudioFixtureCache.cacheKey(scenario: b, providerID: "stub", providerModel: "deterministic-sine")
        #expect(keyA != keyB)
    }
}
