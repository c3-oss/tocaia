import Foundation

public struct OpenAITTSProvider: TTSProvider {
    public let id = "openai"
    public let model: String
    private let baseURL: URL
    private let apiKey: String
    private let urlSession: URLSession
    private let speed: Double

    public init(
        baseURL: URL = URL(string: "https://api.openai.com/v1")!,
        apiKey: String,
        model: String = "tts-1",
        speed: Double = 1.0,
        urlSession: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.speed = max(0.25, min(4.0, speed))
        self.urlSession = urlSession
    }

    public func synthesize(_ request: TTSRequest) async throws -> TTSResult {
        guard !apiKey.isEmpty else {
            throw TTSProviderError.missingKey
        }
        let url = baseURL.appendingPathComponent("audio/speech")
        var httpRequest = URLRequest(url: url)
        httpRequest.httpMethod = "POST"
        httpRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        httpRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        httpRequest.timeoutInterval = 300

        let body: [String: Any] = [
            "model": model,
            "voice": request.voice,
            "input": request.text,
            "response_format": "pcm",
            "speed": speed,
        ]
        httpRequest.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: httpRequest)
        } catch {
            throw TTSProviderError.transport(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw TTSProviderError.transport("non-HTTP response")
        }
        if !(200...299).contains(http.statusCode) {
            throw TTSProviderError.http(
                status: http.statusCode,
                body: HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            )
        }
        return TTSResult(pcm: data, sampleRate: 24_000, channels: 1)
    }
}
