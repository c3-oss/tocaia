import Foundation

public struct MCPToolBridge: Sendable {
    public struct Entry: Sendable {
        public let wireName: String
        public let server: String
        public let tool: String
        public let description: String?
        public let inputSchemaJSON: Data?
    }

    public let entries: [Entry]
    private let byWireName: [String: (server: String, tool: String)]

    public init(tools: [MCPToolDescriptor]) {
        var built: [Entry] = []
        var lookup: [String: (String, String)] = [:]
        for descriptor in tools {
            let base = Self.wireName(server: descriptor.server, tool: descriptor.name)
            // Sanitization and the 64-char cap can map distinct (server, tool)
            // pairs to the same wire name; a collision would advertise a
            // duplicate function and silently misroute a tool call. Give each a
            // distinct name so route(wireName:) is a faithful inverse.
            let wire = Self.disambiguate(base, taken: lookup)
            built.append(Entry(
                wireName: wire,
                server: descriptor.server,
                tool: descriptor.name,
                description: descriptor.description,
                inputSchemaJSON: descriptor.inputSchemaJSON
            ))
            lookup[wire] = (descriptor.server, descriptor.name)
        }
        self.entries = built
        self.byWireName = lookup
    }

    public var isEmpty: Bool { entries.isEmpty }

    public func route(wireName: String) -> (server: String, tool: String)? {
        byWireName[wireName]
    }

    public func toolsPayload() -> [[String: Any]] {
        entries.map { entry in
            var fn: [String: Any] = [
                "name": entry.wireName,
                "parameters": Self.schemaObject(from: entry.inputSchemaJSON),
            ]
            if let description = entry.description {
                fn["description"] = description
            }
            return ["type": "function", "function": fn]
        }
    }

    private static func disambiguate(
        _ base: String,
        taken: [String: (server: String, tool: String)]
    ) -> String {
        guard taken[base] != nil else { return base }
        var n = 2
        while true {
            let suffix = "_\(n)"
            let candidate = String(base.prefix(max(0, 64 - suffix.count))) + suffix
            if taken[candidate] == nil { return candidate }
            n += 1
        }
    }

    private static func wireName(server: String, tool: String) -> String {
        let raw = "\(server)__\(tool)"
        let allowed = raw.unicodeScalars.map { scalar -> Character in
            let ch = Character(scalar)
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "-" { return ch }
            return "_"
        }
        return String(String(allowed).prefix(64))
    }

    private static func schemaObject(from data: Data?) -> Any {
        let fallback: [String: Any] = ["type": "object", "properties": [:]]
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data, options: []) else {
            return fallback
        }
        if var dict = obj as? [String: Any] {
            dict.removeValue(forKey: "$schema")
            return dict
        }
        return obj
    }
}
