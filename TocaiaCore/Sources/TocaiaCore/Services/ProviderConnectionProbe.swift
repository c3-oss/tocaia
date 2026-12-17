import Foundation

public enum ProviderConnectionProbe {
    public enum Outcome: Equatable, Sendable {
        case ready, failed, disconnected, timedOut
    }

    public static func transcription(credentials: OpenAICredentials) async -> Outcome {
        guard !Task.isCancelled, let key = credentials.currentKey(), !key.isEmpty else { return .failed }
        let client = OpenAIRealtimeTranscriptionClient(
            config: .init(apiKey: key, session: .init(), label: "probe")
        )
        let events = client.events.subscribe()
        client.start()
        let outcome = await awaitConfirmation(events)
        await client.stop()
        return outcome
    }

    static func awaitConfirmation(
        _ events: AsyncStream<RealtimeTranscriptEvent>,
        timeout: TimeInterval = 5
    ) async -> Outcome {
        do {
            return try await withTimeout(seconds: timeout, onTimeout: { URLError(.timedOut) }) {
                for await event in events {
                    switch event {
                    case .ready: return .ready
                    case .error: return .failed
                    case .disconnected: return .disconnected
                    default: continue
                    }
                }
                return .disconnected
            }
        } catch let error as URLError where error.code == .timedOut {
            return .timedOut
        } catch {
            return .failed
        }
    }

    public static func chat(
        config: LLMConfig,
        credentials: LLMCredentials,
        urlSession: URLSession = .shared
    ) async -> Outcome {
        do {
            let client = try OpenAIChatClient.from(config: config, credentials: credentials, urlSession: urlSession)
            try await client.probe(model: config.model)
            return .ready
        } catch {
            return .failed
        }
    }
}
