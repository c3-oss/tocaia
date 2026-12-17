import Foundation
import Testing
@testable import TocaiaCore

@Suite("MCPStderrRedactor")
struct MCPStderrRedactorTests {
    @Test("redacts sk-style tokens")
    func redactsOpenAIToken() {
        let out = MCPStderrRedactor.redact("auth failed for sk-ABCDEFGHIJKLMNOPQRSTUVWX1234")
        #expect(!out.contains("sk-ABCDEFGHIJKLMNOPQRSTUVWX"))
        #expect(out.contains("<redacted>"))
    }

    @Test("redacts bearer, slack, github, and aws secrets")
    func redactsCommonSecrets() {
        for secret in [
            "Bearer abc.def-ghi_jkl",
            "xoxb-1234567890-abcdef",
            "ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ012345",
            "AKIAIOSFODNN7EXAMPLE",
        ] {
            let out = MCPStderrRedactor.redact("token=\(secret) end")
            #expect(out.contains("<redacted>"), "expected redaction for \(secret), got \(out)")
        }
    }

    @Test("masks the home directory username in paths")
    func masksUserPath() {
        let out = MCPStderrRedactor.redact("ENOENT at /Users/alice/secret/config.json")
        #expect(!out.contains("/Users/alice"))
        #expect(out.contains("/Users/<user>"))
    }

    @Test("truncates very long lines")
    func truncatesLongLines() {
        let out = MCPStderrRedactor.redact(String(repeating: "x", count: 500))
        #expect(out.count <= 201)
        #expect(out.hasSuffix("…"))
    }

    @Test("leaves clean lines unchanged")
    func leavesCleanLines() {
        #expect(MCPStderrRedactor.redact("server started on port 8080") == "server started on port 8080")
    }

    @Test("redacts full credentials including base64 punctuation and OAuth JSON")
    func redactsStructuredCredentials() {
        for line in [
            "Authorization: Bearer abc+/private==",
            "Authorization: Basic abc+/private==",
            #"{"refresh_token":"private","client_secret":"private"}"#,
            "https://example.org/?api_key=private&access_token=private",
            "xai-1234567890private",
        ] {
            #expect(!MCPStderrRedactor.redact(line).contains("private"))
        }
    }
}
