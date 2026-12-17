import Foundation
import Testing
@testable import TocaiaCore

@Suite("MCPDefaultConfigs")
struct MCPDefaultConfigsTests {
    @Test("which() finds a known binary on enriched PATH")
    func whichFindsKnownBinary() {
        let path = MCPDefaultConfigs.which("ls")
        #expect(path?.isEmpty == false)
        #expect(path?.hasSuffix("/ls") == true)
    }

    @Test("which() returns nil for unknown binary")
    func whichReturnsNilForUnknown() {
        let path = MCPDefaultConfigs.which("nonexistent-binary-zzz-12345")
        #expect(path == nil)
    }

    @Test("enrichedEnvironment() injects Homebrew + system paths into PATH")
    func enrichedEnvironmentInjectsHomebrew() {
        let env = MCPDefaultConfigs.enrichedEnvironment()
        let path = env["PATH"] ?? ""
        #expect(path.contains("/opt/homebrew/bin"))
        #expect(path.contains("/usr/bin"))
    }

    @Test("which() rejects names containing path separators")
    func whichRejectsPathSeparators() {
        #expect(MCPDefaultConfigs.which("../etc/passwd") == nil)
        #expect(MCPDefaultConfigs.which("foo/bar") == nil)
        #expect(MCPDefaultConfigs.which("") == nil)
    }

    @Test("bootSet() never downloads packages at runtime via npx @latest")
    func bootSetDoesNotUseNpxAtLatest() {
        let configs = MCPDefaultConfigs.bootSet()
        for config in configs {
            let arguments = config.stdioTransport?.arguments ?? []
            for argument in arguments {
                #expect(
                    !argument.contains("@latest"),
                    "MCP boot set must not pin '@latest' — would download a new version every launch. Got: \(argument)"
                )
            }
        }
    }

    @Test("filesystem read-only allowlist excludes every write/mutation tool")
    func filesystemAllowlistHasNoWriteTools() {
        for tool in ["write_file", "edit_file", "move_file", "create_directory"] {
            #expect(
                !MCPDefaultConfigs.filesystemReadOnlyTools.contains(tool),
                "default filesystem allowlist must not include mutating tool \(tool)"
            )
        }
        #expect(MCPDefaultConfigs.filesystemReadOnlyTools.contains("read_text_file"))
        #expect(MCPDefaultConfigs.filesystemReadOnlyTools.contains("list_directory"))
    }

    @Test("bootSet() ships the filesystem server with the read-only allowlist")
    func bootSetFilesystemIsAllowlisted() {
        let configs = MCPDefaultConfigs.bootSet()
        guard let filesystem = configs.first(where: { $0.name == "filesystem" }) else {
            return  // npx absent on this host; nothing to assert
        }
        #expect(filesystem.allowedTools == MCPDefaultConfigs.filesystemReadOnlyTools)
        for tool in ["write_file", "edit_file", "move_file", "create_directory"] {
            #expect(filesystem.allowedTools?.contains(tool) != true)
        }
    }

    @Test("notesDir() respects TOCAIA_MCP_NOTES_DIR env override")
    func notesDirRespectsEnvOverride() {
        let original = getenv(MCPDefaultConfigs.notesDirEnvKey)
        let originalValue = original.map { String(cString: $0) }
        defer {
            if let originalValue {
                setenv(MCPDefaultConfigs.notesDirEnvKey, originalValue, 1)
            } else {
                unsetenv(MCPDefaultConfigs.notesDirEnvKey)
            }
        }
        setenv(MCPDefaultConfigs.notesDirEnvKey, "/tmp/tocaia-notes-test", 1)
        #expect(MCPDefaultConfigs.notesDir() == "/tmp/tocaia-notes-test")
    }

    @Test("default servers inherit only launch and locale variables")
    func environmentIsLimited() {
        let keys = Set(MCPDefaultConfigs.enrichedEnvironment().keys)
        #expect(keys.isSubset(of: ["PATH", "HOME", "TMPDIR", "USER", "LANG", "LC_ALL", "LC_CTYPE"]))
        for tool in MCPDefaultConfigs.ripgrepReadOnlyTools {
            #expect(MCPReadOnlyToolFilter.isReadOnly(toolName: tool))
        }
    }
}
