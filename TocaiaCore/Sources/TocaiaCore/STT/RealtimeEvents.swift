import Foundation

public enum RealtimeServerEvent: Sendable {
    case sessionCreated
    case sessionUpdated
    case audioCommitted(itemID: String)
    case transcriptionFailed(itemID: String)
    case transcriptionDelta(itemID: String, delta: String)
    case transcriptionCompleted(itemID: String, transcript: String)
    case error(message: String, code: String?)
    case unknown(type: String)

    public static func decode(_ data: Data) -> RealtimeServerEvent {
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = raw["type"] as? String else {
            return .unknown(type: "")
        }
        switch type {
        case "session.created":
            return .sessionCreated
        case "session.updated":
            return .sessionUpdated
        case "input_audio_buffer.committed":
            return .audioCommitted(itemID: raw["item_id"] as? String ?? "")
        case "conversation.item.input_audio_transcription.failed":
            return .transcriptionFailed(itemID: raw["item_id"] as? String ?? "")
        case "conversation.item.input_audio_transcription.delta":
            let itemID = raw["item_id"] as? String ?? ""
            let delta = raw["delta"] as? String ?? ""
            return .transcriptionDelta(itemID: itemID, delta: delta)
        case "conversation.item.input_audio_transcription.completed":
            let itemID = raw["item_id"] as? String ?? ""
            let text = raw["transcript"] as? String ?? ""
            return .transcriptionCompleted(itemID: itemID, transcript: text)
        case "error":
            if let payload = raw["error"] as? [String: Any] {
                let message = payload["message"] as? String ?? "OpenAI error"
                let code = payload["code"] as? String
                return .error(message: message, code: code)
            }
            return .error(message: "OpenAI error", code: nil)
        default:
            return .unknown(type: type)
        }
    }
}

enum RealtimeClientEvents {
    static func sessionUpdate(config: RealtimeSessionConfig) throws -> String {
        var transcription: [String: Any] = ["model": config.transcriptionModel]
        if let language = config.language {
            transcription["language"] = language
        }
        var input: [String: Any] = [
            "format": ["type": "audio/pcm", "rate": 24_000],
            "transcription": transcription,
        ]
        if let turn = config.turnDetection {
            input["turn_detection"] = ["type": turn]
        }
        if let delay = config.inputDelay {
            transcription["delay"] = delay
            input["transcription"] = transcription
        }
        let body: [String: Any] = [
            "type": "session.update",
            "session": [
                "type": "transcription",
                "audio": ["input": input],
            ],
        ]
        return try serialize(body)
    }

    static func appendAudio(base64: String) throws -> String {
        let body: [String: Any] = [
            "type": "input_audio_buffer.append",
            "audio": base64,
        ]
        return try serialize(body)
    }

    static func commit() throws -> String {
        let body: [String: Any] = ["type": "input_audio_buffer.commit"]
        return try serialize(body)
    }

    private static func serialize(_ body: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: body)
        return String(decoding: data, as: UTF8.self)
    }
}
