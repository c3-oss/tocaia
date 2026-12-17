import Foundation

public struct RealtimeSessionConfig: Sendable {
    public static let defaultTranscriptionModel = "gpt-4o-mini-transcribe"

    public var transcriptionModel: String
    public var language: String?
    public var turnDetection: String?
    public var inputDelay: String?

    public init(
        transcriptionModel: String = RealtimeSessionConfig.defaultTranscriptionModel,
        language: String? = nil,
        turnDetection: String? = "server_vad",
        inputDelay: String? = nil
    ) {
        self.transcriptionModel = transcriptionModel
        self.language = language
        self.turnDetection = turnDetection
        self.inputDelay = inputDelay
    }
}
