import CryptoKit
import Foundation

public struct MatrixConfig: Sendable, Codable, Equatable {
    public let name: String
    public let description: String?
    public let models: [ModelEntry]
    public let scenarios: [ScenarioEntry]
    public let shared: SharedSettings

    public init(
        name: String,
        description: String? = nil,
        models: [ModelEntry],
        scenarios: [ScenarioEntry],
        shared: SharedSettings = .init()
    ) {
        self.name = name
        self.description = description
        self.models = models
        self.scenarios = scenarios
        self.shared = shared
    }

    public struct ModelEntry: Sendable, Codable, Equatable {
        public let id: String
        public let providerID: String
        public let baseURL: String
        public let apiKeyEnv: String?
        public let temperature: Double?
        public let maxTokens: Int?
        public let reasoningEffort: String?
        public let label: String?

        public init(
            id: String,
            providerID: String,
            baseURL: String,
            apiKeyEnv: String? = nil,
            temperature: Double? = nil,
            maxTokens: Int? = nil,
            reasoningEffort: String? = nil,
            label: String? = nil
        ) {
            self.id = id
            self.providerID = providerID
            self.baseURL = baseURL
            self.apiKeyEnv = apiKeyEnv
            self.temperature = temperature
            self.maxTokens = maxTokens
            self.reasoningEffort = reasoningEffort
            self.label = label
        }

        public var displayLabel: String { label ?? id }
    }

    public struct ScenarioEntry: Sendable, Codable, Equatable {
        public let id: String

        public init(id: String) {
            self.id = id
        }
    }

    public struct SharedSettings: Sendable, Codable, Equatable {
        public let speedup: Double?
        public let language: String?
        public let liveGraceSeconds: Double?
        public let inputContext: String?

        public init(
            speedup: Double? = nil,
            language: String? = nil,
            liveGraceSeconds: Double? = nil,
            inputContext: String? = nil
        ) {
            self.speedup = speedup
            self.language = language
            self.liveGraceSeconds = liveGraceSeconds
            self.inputContext = inputContext
        }
    }
}

public enum MatrixConfigError: Error, CustomStringConvertible, Equatable {
    case missingName
    case invalidPathComponent(String)
    case noModels
    case noScenarios
    case duplicateModelID(String)
    case duplicateScenarioID(String)
    case decodeFailed(String)

    public var description: String {
        switch self {
        case .invalidPathComponent(let id): return "matrix name or scenario ID must be one filename component: \(id)"
        case .missingName:                  return "matrix config is missing a name"
        case .noModels:                     return "matrix config has no models"
        case .noScenarios:                  return "matrix config has no scenarios"
        case .duplicateModelID(let id):     return "matrix config has duplicate model id: \(id)"
        case .duplicateScenarioID(let id):  return "matrix config has duplicate scenario id: \(id)"
        case .decodeFailed(let msg):        return "failed to decode matrix config: \(msg)"
        }
    }
}

extension MatrixConfig {
    public func validated() throws -> MatrixConfig {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw MatrixConfigError.missingName
        }
        for id in [name] + scenarios.map(\.id) where !FixtureGenerator.isValidID(id) {
            throw MatrixConfigError.invalidPathComponent(id)
        }
        if models.isEmpty { throw MatrixConfigError.noModels }
        if scenarios.isEmpty { throw MatrixConfigError.noScenarios }

        var modelSeen = Set<String>()
        for m in models {
            if !modelSeen.insert(m.id).inserted {
                throw MatrixConfigError.duplicateModelID(m.id)
            }
        }
        var scenarioSeen = Set<String>()
        for s in scenarios {
            if !scenarioSeen.insert(s.id).inserted {
                throw MatrixConfigError.duplicateScenarioID(s.id)
            }
        }
        return self
    }

    public func sha256Hex() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "" }
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

public enum MatrixConfigIO {
    public static func decode(_ data: Data) throws -> MatrixConfig {
        let decoder = JSONDecoder()
        do {
            let config = try decoder.decode(MatrixConfig.self, from: data)
            return try config.validated()
        } catch let err as MatrixConfigError {
            throw err
        } catch {
            throw MatrixConfigError.decodeFailed(String(describing: error))
        }
    }

    public static func encode(_ config: MatrixConfig) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(config)
    }

    public static func load(from url: URL) throws -> MatrixConfig {
        let data = try Data(contentsOf: url)
        return try decode(data)
    }

    public static func sample(name: String = "sample-matrix") -> MatrixConfig {
        MatrixConfig(
            name: name,
            description: "Example matrix — edit and run via `tocaiactl matrix run --config <path>`",
            models: [
                .init(
                    id: "grok-4.3",
                    providerID: "xai",
                    baseURL: "https://api.x.ai/v1",
                    apiKeyEnv: "TOCAIA_XAI_API_KEY",
                    temperature: 0.2,
                    maxTokens: 2000,
                    reasoningEffort: "low"
                ),
                .init(
                    id: "gpt-5.4-mini",
                    providerID: "openai",
                    baseURL: "https://api.openai.com/v1",
                    apiKeyEnv: "TOCAIA_OPENAI_API_KEY",
                    maxTokens: 2000,
                    reasoningEffort: "low"
                ),
            ],
            scenarios: [
                .init(id: "tocaia-fixture-recall-pt-br"),
                .init(id: "tocaia-mcp-rollout-status-pt-br"),
                .init(id: "tocaia-realtime-bump-status-pt-br"),
            ],
            shared: .init(
                speedup: 1.5,
                language: "pt-BR",
                liveGraceSeconds: 60,
                inputContext: "Reunião de eng do projeto Tocaia (C3-OSS). Org no GitHub é c3-oss; repo principal é tocaia. Sub-módulos: TocaiaCore (library Swift), tocaiactl (CLI), TocaiaUI (SwiftUI shell). STT pode garbar termos técnicos: 'MCP' pode virar 'M-C-P' ou 'empece'; 'Realtime' pode virar 'real time'. Em CamelCase, busque também sem espaço (FileAudioCaptureService em vez de 'file audio capture service'). Números podem perder pontos."
            )
        )
    }
}
