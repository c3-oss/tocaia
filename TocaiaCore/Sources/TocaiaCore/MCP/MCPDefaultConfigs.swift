import Foundation
import MCP

public enum MCPDefaultConfigs {
    public static let notesDirEnvKey = "TOCAIA_MCP_NOTES_DIR"

    /// Read-only tool allowlist for the default `filesystem` server.
    /// `@modelcontextprotocol/server-filesystem` also ships `write_file`,
    /// `edit_file`, `move_file`, and `create_directory`; excluding them keeps
    /// the shipped default honoring the read-only MCP posture.
    public static let filesystemReadOnlyTools: Set<String> = [
        "read_file", "read_text_file", "read_media_file", "read_multiple_files",
        "list_directory", "list_directory_with_sizes", "directory_tree",
        "search_files", "get_file_info", "list_allowed_directories",
    ]

    public static let ripgrepReadOnlyTools: Set<String> = [
        "search", "advanced-search", "list-files", "list-file-types", "count-matches",
    ]

    public static func notesDir() -> String {
        if let override = ProcessInfo.processInfo.environment[notesDirEnvKey],
           !override.isEmpty {
            return override
        }
        return (NSHomeDirectory() as NSString).appendingPathComponent("Documents")
    }

    public static func bootSet() -> [MCPServerConfig] {
        let dir = notesDir()
        var configs: [MCPServerConfig] = []
        if let npx = which("npx") {
            configs.append(MCPServerConfig(
                name: "filesystem",
                executableURL: URL(fileURLWithPath: npx),
                arguments: ["--no-install", "@modelcontextprotocol/server-filesystem", dir],
                environment: enrichedEnvironment(),
                allowedTools: filesystemReadOnlyTools
            ))
        }
        if let ripgrep = which("mcp-ripgrep") {
            configs.append(MCPServerConfig(
                name: "ripgrep",
                executableURL: URL(fileURLWithPath: ripgrep),
                arguments: [],
                environment: ripgrepEnvironment(rootDir: dir),
                allowedTools: ripgrepReadOnlyTools
            ))
        }
        return configs
    }

    /// Homebrew-aware PATH for processes launched outside the shell.
    public static func enrichedEnvironment() -> [String: String] {
        let inherited = ["PATH", "HOME", "TMPDIR", "USER", "LANG", "LC_ALL", "LC_CTYPE"]
        var env = ProcessInfo.processInfo.environment.filter { inherited.contains($0.key) }
        let injected = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        if let existing = env["PATH"], !existing.isEmpty {
            env["PATH"] = "\(injected):\(existing)"
        } else {
            env["PATH"] = injected
        }
        return env
    }

    private static func ripgrepEnvironment(rootDir: String) -> [String: String] {
        var env = enrichedEnvironment()
        env["MCP_RIPGREP_DIR"] = rootDir
        env["RG_ROOT"] = rootDir
        return env
    }

    public static func runProbe(host: any MCPHostService) async {
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        let servers = await host.registeredServers
        let dir = notesDir()
        for snapshot in servers where snapshot.state == .ready {
            switch snapshot.name {
            case "filesystem":
                _ = try? await host.callDuringMeeting(
                    server: "filesystem",
                    tool: "list_directory",
                    arguments: ["path": .string(dir)]
                )
            case "ripgrep":
                _ = try? await host.callDuringMeeting(
                    server: "ripgrep",
                    tool: "search",
                    arguments: ["pattern": .string("TODO")]
                )
            default:
                continue
            }
        }
    }

    /// Shell-free PATH lookup.
    public static func which(_ name: String) -> String? {
        guard !name.isEmpty,
              !name.contains("/"),
              !name.contains("..") else { return nil }
        let fm = FileManager.default
        var searched = Set<String>()
        var directories: [String] = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        if let envPath = ProcessInfo.processInfo.environment["PATH"], !envPath.isEmpty {
            directories.append(contentsOf: envPath.split(separator: ":").map(String.init))
        }
        for dir in directories where searched.insert(dir).inserted {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}
