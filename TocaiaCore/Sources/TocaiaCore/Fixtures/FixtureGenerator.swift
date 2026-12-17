import Foundation

public struct FixtureMetadata: Sendable, Codable {
    public struct TurnSegment: Sendable, Codable {
        public let index: Int
        public let speaker: String
        public let text: String
        public let voice: String
        public let startSeconds: Double
        public let endSeconds: Double
    }

    public let scriptID: String
    public let language: String
    public let topic: String?
    public let durationSeconds: Double
    public let sampleRate: Int
    public let channels: Int
    public let bitsPerSample: Int
    public let provider: String
    public let model: String
    public let seed: UInt64?
    public let participants: [MeetingScript.Participant]
    public let turns: [TurnSegment]
    public let audioPath: String
    public let generatedAtISO8601: String
}

public struct GeneratedFixture: Sendable {
    public let audioURL: URL
    public let metadataURL: URL
    public let metadata: FixtureMetadata
}

public struct FixtureGenerator: Sendable {
    public struct Options: Sendable {
        public let interTurnGapSeconds: Double
        public let defaultVoices: [String]
        public let now: @Sendable () -> Date

        public init(
            interTurnGapSeconds: Double = 0.4,
            defaultVoices: [String] = ["alloy", "echo", "fable", "onyx", "nova", "shimmer"],
            now: @Sendable @escaping () -> Date = { Date() }
        ) {
            self.interTurnGapSeconds = interTurnGapSeconds
            self.defaultVoices = defaultVoices
            self.now = now
        }
    }

    private let provider: TTSProvider
    private let options: Options

    public init(provider: TTSProvider, options: Options = Options()) {
        self.provider = provider
        self.options = options
    }

    static func isValidID(_ id: String) -> Bool {
        !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !id.contains("/") && !id.contains("\0") && id != "." && id != ".."
    }

    package static func checkOutputs(_ paths: [URL], sourceURL: URL?) throws {
        guard let sourceURL else { return }
        let source = sourceURL.standardizedFileURL.resolvingSymlinksInPath().path
        for path in paths {
            let destination = path.standardizedFileURL.resolvingSymlinksInPath().path
            if destination.caseInsensitiveCompare(source) == .orderedSame {
                throw MeetingScriptError.outputCollision
            }
        }
    }

    public func generate(
        script: MeetingScript,
        outputDirectory: URL,
        sourceURL: URL? = nil
    ) async throws -> GeneratedFixture {
        let validated = try script.validated()
        let audioURL = outputDirectory.appendingPathComponent("\(validated.id).wav")
        let metadataURL = outputDirectory.appendingPathComponent("\(validated.id).metadata.json")
        try Self.checkOutputs([audioURL, metadataURL], sourceURL: sourceURL)
        let voices = voiceMap(for: validated)

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        var pcm = Data()
        var segments: [FixtureMetadata.TurnSegment] = []
        let sampleRate = 24_000
        let channels = 1

        for (index, turn) in validated.turns.enumerated() {
            let voice = voices[turn.speaker] ?? options.defaultVoices.first ?? "alloy"
            let request = TTSRequest(
                text: turn.text,
                voice: voice,
                language: validated.language,
                speakerName: turn.speaker
            )
            let result = try await provider.synthesize(request)
            guard result.sampleRate == sampleRate, result.channels == channels,
                  !result.pcm.isEmpty, result.pcm.count.isMultiple(of: 2) else {
                throw TTSProviderError.unsupportedFormat("expected nonempty 24 kHz mono S16LE PCM")
            }

            let startSamples = pcm.count / (2 * channels)
            pcm.append(result.pcm)
            let endSamples = pcm.count / (2 * channels)
            let startSeconds = Double(startSamples) / Double(sampleRate)
            let endSeconds = Double(endSamples) / Double(sampleRate)
            segments.append(
                FixtureMetadata.TurnSegment(
                    index: index,
                    speaker: turn.speaker,
                    text: turn.text,
                    voice: voice,
                    startSeconds: startSeconds,
                    endSeconds: endSeconds
                )
            )

            let defaultGap = index < validated.turns.count - 1 ? options.interTurnGapSeconds : 0
            let gap = turn.pauseAfterSeconds ?? defaultGap
            if gap > 0 {
                let samples = gap * Double(sampleRate)
                guard samples <= Double(Int(UInt32.max) - 36 - pcm.count) / 2 else {
                    throw TTSProviderError.unsupportedFormat("pause exceeds the WAV size limit")
                }
                let silenceFrames = Int(samples)
                let silenceBytes = silenceFrames * 2 * channels
                pcm.append(Data(repeating: 0, count: silenceBytes))
            }
        }

        let wav = WAVWriter.encode(pcm: pcm, sampleRate: sampleRate, channels: channels)
        try wav.write(to: audioURL, options: .atomic)

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        let metadata = FixtureMetadata(
            scriptID: validated.id,
            language: validated.language,
            topic: validated.topic,
            durationSeconds: Double(pcm.count) / Double(sampleRate * channels * 2),
            sampleRate: sampleRate,
            channels: channels,
            bitsPerSample: 16,
            provider: provider.id,
            model: provider.model,
            seed: validated.seed,
            participants: validated.participants,
            turns: segments,
            audioPath: audioURL.lastPathComponent,
            generatedAtISO8601: formatter.string(from: options.now())
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let metaData = try encoder.encode(metadata)
        try metaData.write(to: metadataURL, options: .atomic)

        return GeneratedFixture(audioURL: audioURL, metadataURL: metadataURL, metadata: metadata)
    }

    private func voiceMap(for script: MeetingScript) -> [String: String] {
        var map: [String: String] = [:]
        for (index, participant) in script.participants.enumerated() {
            if let voice = participant.voice, !voice.isEmpty {
                map[participant.name] = voice
            } else if !options.defaultVoices.isEmpty {
                map[participant.name] = options.defaultVoices[index % options.defaultVoices.count]
            }
        }
        return map
    }
}
