import Foundation
import Testing
@testable import TocaiaCore

@Suite("MCPReadOnlyToolFilter")
struct MCPReadOnlyToolFilterTests {
    @Test("filesystem write tools are classified mutating")
    func filesystemWritesAreMutating() {
        for name in ["write_file", "edit_file", "move_file", "create_directory"] {
            #expect(MCPReadOnlyToolFilter.isMutating(toolName: name), "\(name) should be mutating")
        }
    }

    @Test("filesystem read tools are classified read-only")
    func filesystemReadsAreReadOnly() {
        for name in [
            "read_file", "read_text_file", "read_media_file", "read_multiple_files",
            "list_directory", "directory_tree", "search_files", "get_file_info",
            "list_allowed_directories",
        ] {
            #expect(MCPReadOnlyToolFilter.isReadOnly(toolName: name), "\(name) should be read-only")
        }
    }

    @Test("GitHub mutating tools are classified mutating")
    func githubWritesAreMutating() {
        for name in [
            "create_or_update_file", "delete_file", "push_files", "create_pull_request",
            "merge_pull_request", "update_pull_request", "create_branch", "create_repository",
            "fork_repository", "add_issue_comment", "issue_write", "sub_issue_write",
            "pull_request_review_write", "add_comment_to_pending_review",
        ] {
            #expect(MCPReadOnlyToolFilter.isMutating(toolName: name), "\(name) should be mutating")
        }
    }

    @Test("GitHub read tools survive the filter")
    func githubReadsAreReadOnly() {
        for name in [
            "search_pull_requests", "get_pull_request_status", "list_commits",
            "search_repositories", "search_code", "search_issues",
        ] {
            #expect(MCPReadOnlyToolFilter.isReadOnly(toolName: name), "\(name) should be read-only")
        }
    }

    @Test("camelCase tool names are tokenized for classification")
    func camelCaseIsClassified() {
        #expect(MCPReadOnlyToolFilter.isMutating(toolName: "writeFile"))
        #expect(MCPReadOnlyToolFilter.isMutating(toolName: "createDirectory"))
        #expect(MCPReadOnlyToolFilter.isReadOnly(toolName: "listDirectory"))
    }

    @Test("an acronym before a mutating verb cannot conceal it in an allowed tool")
    func acronymBoundaries() {
        let writes = [
            "readHTTPDelete", "getAPIUpdate", "listDBDrop", "fetchURLPost",
            "readHTTP2Delete", "readHTTPDelete2", "get_and_delete2", "get2delete"
        ]
        let reads = ["readHTTPHeaders", "getAPIStatus", "listDBTables", "fetchURLPreview", "readJSON", "getV2Status"]
        let server = MCPServerConfig(
            name: "docs", transport: .stdio(.init(executableURL: URL(fileURLWithPath: "/dev/null"))),
            allowedTools: Set(writes + reads)
        )
        #expect(MCPReadOnlyToolFilter.tokenize("readHTTPDelete") == ["read", "http", "delete"])
        for name in writes {
            let tool = MCPToolDescriptor(server: "docs", name: name, readOnlyHint: true)
            #expect(MCPReadOnlyToolFilter.isMutating(toolName: name))
            #expect(!MCPReadOnlyToolFilter.isReadOnly(toolName: name))
            #expect(!MCPReadOnlyToolFilter.permits(tool, on: server))
        }
        for name in reads {
            let tool = MCPToolDescriptor(server: "docs", name: name)
            #expect(MCPReadOnlyToolFilter.isReadOnly(toolName: name))
            #expect(MCPReadOnlyToolFilter.permits(tool, on: server))
        }
    }

    @Test("readOnly() drops mutating tools from a mixed set")
    func readOnlyDropsMutating() {
        let tools = [
            MCPToolDescriptor(server: "filesystem", name: "read_file"),
            MCPToolDescriptor(server: "filesystem", name: "write_file"),
            MCPToolDescriptor(server: "filesystem", name: "list_directory"),
            MCPToolDescriptor(server: "GitHub", name: "merge_pull_request"),
            MCPToolDescriptor(server: "GitHub", name: "search_pull_requests"),
        ]
        let kept = MCPReadOnlyToolFilter.readOnly(tools).map(\.name)
        #expect(kept == ["read_file", "list_directory", "search_pull_requests"])
    }

    @Test("a write tool advertised by a stub host is neither bridged nor routable")
    func suggestionBridgeExcludesWriteTools() {
        let advertised = [
            MCPToolDescriptor(server: "filesystem", name: "read_file"),
            MCPToolDescriptor(server: "filesystem", name: "write_file"),
        ]
        let bridge = MCPToolBridge(tools: MCPReadOnlyToolFilter.readOnly(advertised))
        let wireNames = bridge.entries.map(\.wireName)
        #expect(wireNames.contains { $0.contains("read_file") })
        #expect(!wireNames.contains { $0.contains("write_file") })
        #expect(bridge.route(wireName: "filesystem__write_file") == nil)
    }

    @Test("meetings require an exact, per-server read-only grant")
    func requirePerServerPermission() {
        let url = URL(fileURLWithPath: "/dev/null")
        let allowed = MCPServerConfig(
            name: "docs", executableURL: url, arguments: [], environment: [:], allowedTools: ["read_file", "unknown", "send_message"]
        )
        let read = MCPToolDescriptor(server: "docs", name: "read_file")
        #expect(MCPReadOnlyToolFilter.permits(read, on: allowed))
        #expect(!MCPReadOnlyToolFilter.permits(read, on: .init(name: "docs", executableURL: url, arguments: [], environment: [:])))
        #expect(!MCPReadOnlyToolFilter.permits(.init(server: "other", name: "read_file"), on: allowed))
        #expect(!MCPReadOnlyToolFilter.permits(.init(server: "docs", name: "get_file"), on: allowed))
        #expect(!MCPReadOnlyToolFilter.permits(.init(server: "docs", name: "unknown"), on: allowed))
        #expect(!MCPReadOnlyToolFilter.permits(
            .init(server: "docs", name: "read_file", readOnlyHint: false), on: allowed
        ))
        #expect(!MCPReadOnlyToolFilter.permits(
            .init(server: "docs", name: "send_message", readOnlyHint: true), on: allowed
        ))
        for name in ["close_issue", "archive_channel", "DELETE_ITEM", "unknown", "get_and_execute"] {
            #expect(!MCPReadOnlyToolFilter.isReadOnly(toolName: name))
        }
    }
}
