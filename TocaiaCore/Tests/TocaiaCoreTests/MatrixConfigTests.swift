import Foundation
import Testing
@testable import TocaiaCore

@Suite("MatrixConfig")
struct MatrixConfigTests {

    @Test("Sample config round-trips through encode+decode")
    func sampleRoundtrip() throws {
        let original = MatrixConfigIO.sample(name: "rt")
        let data = try MatrixConfigIO.encode(original)
        let decoded = try MatrixConfigIO.decode(data)
        #expect(decoded == original)
    }

    @Test("validated() rejects empty name")
    func missingName() {
        let bad = MatrixConfig(
            name: "  ",
            models: [
                .init(id: "x", providerID: "openai", baseURL: "https://api.openai.com/v1"),
            ],
            scenarios: [.init(id: "s1")]
        )
        #expect(throws: MatrixConfigError.missingName) {
            _ = try bad.validated()
        }
    }

    @Test("Matrix paths stay inside the configured directories")
    func invalidPaths() {
        #expect(throws: MatrixConfigError.invalidPathComponent("../escape")) {
            _ = try MatrixConfigIO.sample(name: "../escape").validated()
        }
        let config = MatrixConfig(name: "matrix", models: MatrixConfigIO.sample().models, scenarios: [.init(id: "../file")])
        #expect(throws: MatrixConfigError.invalidPathComponent("../file")) { _ = try config.validated() }
    }

    @Test("validated() rejects empty models")
    func noModels() {
        let bad = MatrixConfig(
            name: "x",
            models: [],
            scenarios: [.init(id: "s1")]
        )
        #expect(throws: MatrixConfigError.noModels) {
            _ = try bad.validated()
        }
    }

    @Test("validated() rejects empty scenarios")
    func noScenarios() {
        let bad = MatrixConfig(
            name: "x",
            models: [.init(id: "x", providerID: "openai", baseURL: "https://api.openai.com/v1")],
            scenarios: []
        )
        #expect(throws: MatrixConfigError.noScenarios) {
            _ = try bad.validated()
        }
    }

    @Test("validated() rejects duplicate model ids")
    func duplicateModels() {
        let bad = MatrixConfig(
            name: "x",
            models: [
                .init(id: "dup", providerID: "openai", baseURL: "https://api.openai.com/v1"),
                .init(id: "dup", providerID: "xai", baseURL: "https://api.x.ai/v1"),
            ],
            scenarios: [.init(id: "s1")]
        )
        #expect(throws: MatrixConfigError.duplicateModelID("dup")) {
            _ = try bad.validated()
        }
    }

    @Test("validated() rejects duplicate scenario ids")
    func duplicateScenarios() {
        let bad = MatrixConfig(
            name: "x",
            models: [.init(id: "m", providerID: "openai", baseURL: "https://api.openai.com/v1")],
            scenarios: [.init(id: "dup"), .init(id: "dup")]
        )
        #expect(throws: MatrixConfigError.duplicateScenarioID("dup")) {
            _ = try bad.validated()
        }
    }

    @Test("sha256Hex differs between distinct configs")
    func hashSensitivity() throws {
        let a = MatrixConfigIO.sample(name: "a")
        let b = MatrixConfigIO.sample(name: "b")
        #expect(a.sha256Hex() != b.sha256Hex())
    }

    @Test("ModelEntry.displayLabel falls back to id when label nil")
    func displayLabelFallback() {
        let m = MatrixConfig.ModelEntry(id: "foo", providerID: "openai", baseURL: "x")
        #expect(m.displayLabel == "foo")
        let m2 = MatrixConfig.ModelEntry(id: "foo", providerID: "openai", baseURL: "x", label: "Foo (tuned)")
        #expect(m2.displayLabel == "Foo (tuned)")
    }
}
