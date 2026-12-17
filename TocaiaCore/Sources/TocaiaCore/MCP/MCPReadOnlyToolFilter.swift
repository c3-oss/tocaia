import Foundation

public enum MCPReadOnlyToolFilter {
    public static let mutatingVerbs: Set<String> = [
        "write", "edit", "create", "update", "delete", "remove", "move",
        "rename", "copy", "merge", "push", "add", "fork", "comment",
        "post", "send", "set", "put", "patch", "insert", "append",
        "upload", "publish", "deploy", "destroy", "drop", "truncate",
        "replace", "modify", "save", "mkdir", "rmdir", "clear", "reset",
        "revoke", "grant", "assign", "close", "archive", "execute", "run", "apply", "submit",
    ]

    private static let readVerbs: Set<String> = [
        "read", "get", "find", "list", "search", "lookup", "describe", "fetch", "count",
    ]

    public static func isMutating(toolName: String) -> Bool {
        tokenize(toolName).contains { mutatingVerbs.contains($0) }
    }

    static func permits(_ tool: MCPToolDescriptor, on server: MCPServerConfig) -> Bool {
        guard server.name == tool.server, server.allowedTools?.contains(tool.name) == true else { return false }
        return isReadOnly(toolName: tool.name, hint: tool.readOnlyHint)
    }

    public static func isReadOnly(toolName: String) -> Bool {
        isReadOnly(toolName: toolName, hint: nil)
    }

    private static func isReadOnly(toolName: String, hint: Bool?) -> Bool {
        guard hint != false else { return false }
        let words = tokenize(toolName)
        guard let first = words.first, !words.contains(where: mutatingVerbs.contains) else { return false }
        return hint == true || readVerbs.contains(first)
            || ["directory_tree", "advanced-search", "issue_read", "pull_request_read"].contains(toolName)
    }

    public static func readOnly(_ tools: [MCPToolDescriptor]) -> [MCPToolDescriptor] {
        tools.filter { $0.readOnlyHint != false && isReadOnly(toolName: $0.name) }
    }

    static func tokenize(_ name: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        func flush() {
            if !current.isEmpty {
                tokens.append(current.lowercased())
                current = ""
            }
        }
        for index in name.indices {
            let ch = name[index]
            guard ch.isLetter else {
                flush()
                continue
            }
            if ch.isUppercase, let previous = current.last {
                let next = name.index(after: index)
                let startsWord = next < name.endIndex && name[next].isLowercase
                if previous.isLowercase || startsWord { flush() }
            }
            current.append(ch)
        }
        flush()
        return tokens
    }
}
