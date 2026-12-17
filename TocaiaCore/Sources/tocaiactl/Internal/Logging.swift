import Foundation

enum CLI {
    static func stderr(_ message: String) {
        let stamped = "[\(timestamp())] \(message)\n"
        FileHandle.standardError.write(Data(stamped.utf8))
    }

    static func stdout(_ message: String) {
        FileHandle.standardOutput.write(Data((message + "\n").utf8))
    }

    private static func timestamp() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: Date())
    }
}
