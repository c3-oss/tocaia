import Foundation

public enum OpenAIChatClientError: Error, CustomStringConvertible {
    case missingKey
    case http(status: Int)
    case rateLimited(retryAfter: TimeInterval?)
    case transport
    case decode
    case provider

    public var description: String {
        switch self {
        case .missingKey:          return "LLM API key missing"
        case .http(let status):    return "HTTP \(status)"
        case .rateLimited(let ra): return ra.map { "Rate limited, retry after \($0) s" } ?? "Rate limited"
        case .transport:           return "Could not connect to the provider"
        case .decode:              return "Invalid provider response"
        case .provider:            return "Provider rejected the request"
        }
    }

    var telemetry: String {
        switch self {
        case .missingKey:          return "llm_key_missing"
        case .http(let status):    return "http_\(status)"
        case .rateLimited(let ra): return "rate_limited:\(ra ?? -1)"
        case .transport:           return "transport:failed"
        case .decode:              return "parse_failed:response"
        case .provider:            return "error:provider"
        }
    }
}

public struct OpenAIToolCall: Sendable, Decodable {
    public let id: String
    public let type: String?
    public let function: OpenAIFunctionCall
}

public struct OpenAIFunctionCall: Sendable, Decodable {
    public let name: String
    public let arguments: String
}

public struct OpenAIResponseMessage: Sendable, Decodable {
    public let role: String
    public let content: String?
    public let tool_calls: [OpenAIToolCall]?
}

public struct OpenAIChoice: Sendable, Decodable {
    public let finish_reason: String?
    public let message: OpenAIResponseMessage
}

public struct OpenAIUsage: Sendable, Decodable {
    public let prompt_tokens: Int?
    public let completion_tokens: Int?
    public let total_tokens: Int?
}

public struct OpenAIChatResponse: Sendable, Decodable {
    public let choices: [OpenAIChoice]
    public let usage: OpenAIUsage?
    public let error: OpenAIErrorBody?
}

public struct OpenAIErrorBody: Sendable, Decodable {
    public let message: String?
    public let type: String?
    public let code: String?
}

public final class OpenAIChatClient: Sendable {
    public let baseURL: URL
    private let apiKey: String
    private let urlSession: URLSession

    public init(baseURL: URL, apiKey: String, urlSession: URLSession = .shared) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.urlSession = urlSession
    }

    public static func from(
        config: LLMConfig,
        credentials: LLMCredentials,
        urlSession: URLSession = .shared
    ) throws -> OpenAIChatClient {
        guard let key = credentials.currentKey(for: config.baseURL), !key.isEmpty else {
            throw OpenAIChatClientError.missingKey
        }
        return OpenAIChatClient(baseURL: config.baseURL, apiKey: key, urlSession: urlSession)
    }

    static func requestBody(model: String, messages: [[String: Any]], maxTokens: Int) -> [String: Any] {
        ["model": model, "max_completion_tokens": maxTokens, "messages": messages]
    }

    public func probe(model: String) async throws {
        let response = try await chatCompletion(body: Self.requestBody(
            model: model,
            messages: [["role": "user", "content": "Reply with OK."]],
            maxTokens: 256
        ))
        guard !Self.firstText(response).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw OpenAIChatClientError.decode
        }
    }

    public func chatCompletion(body: [String: Any]) async throws -> OpenAIChatResponse {
        try Task.checkCancellation()
        let url = baseURL.appendingPathComponent("chat/completions")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await urlSession.data(for: request, delegate: SameOriginRedirects())
        } catch {
            try Task.checkCancellation()
            throw OpenAIChatClientError.transport
        }
        guard let http = response as? HTTPURLResponse else {
            throw OpenAIChatClientError.transport
        }
        if http.statusCode == 429 {
            let retryAfter = http.value(forHTTPHeaderField: "retry-after").flatMap(TimeInterval.init)
            throw OpenAIChatClientError.rateLimited(retryAfter: retryAfter)
        }
        guard (200...299).contains(http.statusCode) else {
            throw OpenAIChatClientError.http(status: http.statusCode)
        }
        guard let decoded = try? JSONDecoder().decode(OpenAIChatResponse.self, from: data) else {
            throw OpenAIChatClientError.decode
        }
        guard decoded.error == nil else { throw OpenAIChatClientError.provider }
        return decoded
    }

    public static func firstText(_ response: OpenAIChatResponse) -> String {
        response.choices.first?.message.content ?? ""
    }

    static func decodeObject<T: Decodable>(_ type: T.Type, from text: String) -> T? {
        guard let first = text.firstIndex(of: "{"), let last = text.lastIndex(of: "}"), first < last else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: Data(text[first...last].utf8))
    }
}

private final class SameOriginRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let source = task.originalRequest?.url, let destination = request.url,
              LLMCredentials.sameOrigin(source, destination) else { return nil }
        return request
    }
}
