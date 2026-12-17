import Foundation
import Testing
@testable import TocaiaCore

@Suite("Fixtures")
struct FixturesTests {
    @Test("WAVWriter emits a valid 24kHz mono S16LE header for known PCM")
    func wavHeaderShape() {
        let pcm = Data(repeating: 0, count: 480 * 2)
        let wav = WAVWriter.encode(pcm: pcm, sampleRate: 24_000, channels: 1)
        #expect(wav.count == 44 + pcm.count)
        #expect(wav.prefix(4) == Data("RIFF".utf8))
        #expect(wav.subdata(in: 8..<12) == Data("WAVE".utf8))
        #expect(wav.subdata(in: 12..<16) == Data("fmt ".utf8))
        let sampleRate = wav.subdata(in: 24..<28).withUnsafeBytes { $0.load(as: UInt32.self) }
        #expect(sampleRate == 24_000)
        let channels = wav.subdata(in: 22..<24).withUnsafeBytes { $0.load(as: UInt16.self) }
        #expect(channels == 1)
        let bitsPerSample = wav.subdata(in: 34..<36).withUnsafeBytes { $0.load(as: UInt16.self) }
        #expect(bitsPerSample == 16)
        #expect(wav.subdata(in: 36..<40) == Data("data".utf8))
    }

    @Test("StubTTSProvider produces deterministic PCM proportional to text length")
    func stubProducesDeterministicPCM() async throws {
        let provider = StubTTSProvider()
        let request = TTSRequest(text: "hello world", voice: "alloy", language: "en-US", speakerName: "Ana")
        let first = try await provider.synthesize(request)
        let second = try await provider.synthesize(request)
        #expect(first.pcm == second.pcm)
        #expect(first.sampleRate == 24_000)
        #expect(first.channels == 1)
        #expect(first.pcm.count > 0)
        #expect(first.pcm.count % 2 == 0)

        let longer = try await provider.synthesize(
            TTSRequest(text: String(repeating: "hello world ", count: 8), voice: "alloy", language: "en-US", speakerName: "Ana")
        )
        #expect(longer.pcm.count > first.pcm.count)
    }

    @Test("StubTTSProvider assigns distinct frequencies per speaker name")
    func stubAssignsDistinctFrequenciesPerSpeaker() {
        let ana = StubTTSProvider.frequency(forSpeaker: "Ana")
        let bruno = StubTTSProvider.frequency(forSpeaker: "Bruno")
        #expect(ana != bruno)
    }

    @Test("MeetingScriptIO round-trips the sample PT-BR script")
    func meetingScriptRoundTrips() throws {
        let original = SampleMeetingScripts.ptBR()
        let data = try MeetingScriptIO.encode(original)
        let decoded = try MeetingScriptIO.decode(data)
        #expect(decoded == original)
    }

    @Test("MeetingScript.validated rejects turns that reference unknown speakers")
    func validatedRejectsUnknownSpeaker() {
        let script = MeetingScript(
            id: "x",
            language: "en-US",
            participants: [.init(name: "Ana")],
            turns: [.init(speaker: "Bruno", text: "hi")]
        )
        #expect(throws: MeetingScriptError.self) {
            try script.validated()
        }
    }

    @Test("Script IDs must be file names", arguments: ["../outside", "/abs", ".", "..", "nested/path"])
    func rejectsUnsafeID(_ id: String) {
        let sample = SampleMeetingScripts.enUS()
        let script = MeetingScript(id: id, language: "en-US", participants: sample.participants, turns: sample.turns)
        #expect(throws: MeetingScriptError.invalidID) { _ = try script.validated() }
    }

    @Test("An explicit pause after the last turn appends silence to the WAV")
    func finalPause() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let script = MeetingScript(
            id: "tail", language: "en-US", participants: [.init(name: "Ana")],
            turns: [.init(speaker: "Ana", text: "Last question?", pauseAfterSeconds: 0.5)]
        )
        let fixture = try await FixtureGenerator(provider: StubTTSProvider())
            .generate(script: script, outputDirectory: tmp)
        let end = try #require(fixture.metadata.turns.last?.endSeconds)
        let pcm = try WAVReader.decode(contentsOf: fixture.audioURL).pcm
        #expect(abs(fixture.metadata.durationSeconds - end - 0.5) < 0.0001)
        #expect(pcm.suffix(24_000) == Data(count: 24_000))
    }

    @Test("FixtureGenerator writes audio + metadata in stub mode")
    func generatorWritesArtifacts() async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("tocaia-fixtures-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let script = MeetingScript(
            id: "smoke-test",
            language: "en-US",
            topic: "smoke",
            participants: [
                .init(name: "Ana", voice: "alloy"),
                .init(name: "Bruno", voice: "echo"),
            ],
            turns: [
                .init(speaker: "Ana", text: "hello there"),
                .init(speaker: "Bruno", text: "and a reply"),
            ]
        )
        let frozen = Date(timeIntervalSince1970: 1_700_000_000)
        let generator = FixtureGenerator(
            provider: StubTTSProvider(),
            options: .init(interTurnGapSeconds: 0.1, now: { frozen })
        )
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        let sourceURL = tmp.appendingPathComponent("smoke-test.json")
        let original = try MeetingScriptIO.encode(script)
        try original.write(to: sourceURL)
        let fixture = try await generator.generate(script: script, outputDirectory: tmp, sourceURL: sourceURL)
        #expect(try Data(contentsOf: sourceURL) == original)
        #expect(fixture.metadataURL.lastPathComponent == "smoke-test.metadata.json")
        await #expect(throws: MeetingScriptError.outputCollision) {
            _ = try await generator.generate(script: script, outputDirectory: tmp, sourceURL: fixture.metadataURL)
        }
        #expect(FileManager.default.fileExists(atPath: fixture.audioURL.path))
        #expect(FileManager.default.fileExists(atPath: fixture.metadataURL.path))
        let wavData = try Data(contentsOf: fixture.audioURL)
        #expect(wavData.prefix(4) == Data("RIFF".utf8))
        #expect(fixture.metadata.turns.count == 2)
        #expect(fixture.metadata.provider == "stub")
        #expect(fixture.metadata.sampleRate == 24_000)
        #expect(fixture.metadata.durationSeconds > 0)
        let firstTurn = fixture.metadata.turns[0]
        let secondTurn = fixture.metadata.turns[1]
        #expect(abs(secondTurn.startSeconds - firstTurn.endSeconds - 0.1) < 0.0001)
        #expect(secondTurn.endSeconds == fixture.metadata.durationSeconds)
    }
}
