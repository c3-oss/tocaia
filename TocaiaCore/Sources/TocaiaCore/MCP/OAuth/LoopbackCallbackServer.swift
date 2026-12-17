import Foundation
@preconcurrency import Darwin

public final class LoopbackCallbackServer: @unchecked Sendable {
    public enum Failure: Error, Sendable, Equatable {
        case bindFailed(String)
        case timeout
        case cancelled
        case malformedRequest
    }

    public let redirectURI: URL

    private let listenFD: Int32
    private let port: UInt16
    private let path: String
    private let timeout: TimeInterval
    private let acceptQueue: DispatchQueue
    private let acceptSource: DispatchSourceRead

    private let callbacks = AsyncThrowingStream<URL, Error>.makeStream(bufferingPolicy: .bufferingOldest(1))

    private init(
        listenFD: Int32,
        port: UInt16,
        path: String,
        timeout: TimeInterval
    ) {
        self.listenFD = listenFD
        self.port = port
        self.path = path
        self.timeout = timeout
        self.acceptQueue = DispatchQueue(label: "tocaia.mcp.oauth.loopback.\(port)")
        self.acceptSource = DispatchSource.makeReadSource(
            fileDescriptor: listenFD,
            queue: acceptQueue
        )
        self.redirectURI = URL(string: "http://127.0.0.1:\(port)\(path)")!
    }

    public static func start(
        path: String = "/callback",
        timeout: TimeInterval = 300
    ) throws -> LoopbackCallbackServer {
        try startInternal(port: 0, path: path, timeout: timeout)
    }

    public static func start(
        port: UInt16,
        path: String = "/callback",
        timeout: TimeInterval = 300
    ) throws -> LoopbackCallbackServer {
        try startInternal(port: port, path: path, timeout: timeout)
    }

    /// Callers must tolerate that another process may claim the port before they bind again.
    public static func reservePort() throws -> UInt16 {
        let (fd, port) = try bindLoopback(port: 0)
        _ = Darwin.close(fd)
        return port
    }

    private static func startInternal(
        port: UInt16,
        path: String,
        timeout: TimeInterval
    ) throws -> LoopbackCallbackServer {
        let (fd, assignedPort) = try bindLoopback(port: port)
        if Darwin.listen(fd, 1) != 0 {
            let code = errno
            _ = Darwin.close(fd)
            throw Failure.bindFailed(posixMessage("listen", code))
        }
        let server = LoopbackCallbackServer(
            listenFD: fd,
            port: assignedPort,
            path: path,
            timeout: timeout
        )
        server.installAcceptHandler()
        return server
    }

    private static func bindLoopback(port: UInt16) throws -> (fd: Int32, port: UInt16) {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw Failure.bindFailed(posixMessage("socket", errno))
        }
        var on: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(port).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")

        let bindResult = withUnsafePointer(to: &addr) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let code = errno
            _ = Darwin.close(fd)
            throw Failure.bindFailed(posixMessage("bind", code))
        }

        var bound = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &bound) { pointer -> Int32 in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                Darwin.getsockname(fd, sockaddrPointer, &length)
            }
        }
        guard nameResult == 0 else {
            let code = errno
            _ = Darwin.close(fd)
            throw Failure.bindFailed(posixMessage("getsockname", code))
        }

        let assigned = UInt16(bigEndian: bound.sin_port)
        guard assigned > 0 else {
            _ = Darwin.close(fd)
            throw Failure.bindFailed("no_port_assigned")
        }
        return (fd, assigned)
    }

    private func installAcceptHandler() {
        let serverFD = listenFD
        let source = acceptSource
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let clientFD = Darwin.accept(serverFD, nil, nil)
            guard clientFD >= 0 else { return }
            self.handle(clientFD: clientFD)
        }
        source.setCancelHandler {
            _ = Darwin.close(serverFD)
        }
        source.resume()
    }

    private func handle(clientFD: Int32) {
        defer { _ = Darwin.close(clientFD) }
        var deadline = timeval(tv_sec: 2, tv_usec: 0)
        var on: Int32 = 1
        _ = Darwin.setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &deadline, socklen_t(MemoryLayout<timeval>.size))
        _ = Darwin.setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let data = readUpTo(8192, from: clientFD)
        guard !data.isEmpty,
              let requestLine = Self.firstRequestLine(from: data),
              let target = Self.requestTarget(from: requestLine)
        else {
            sendResponse(clientFD: clientFD, status: "400 Bad Request", body: "")
            return
        }

        if target == path || target.hasPrefix(path + "?"),
           let url = URL(string: "http://127.0.0.1:\(port)\(target)")
        {
            let body = "<!doctype html><html><body><p>You may now close this window.</p></body></html>"
            sendResponse(clientFD: clientFD, status: "200 OK", body: body)
            callbacks.continuation.yield(url)
            callbacks.continuation.finish()
        } else {
            sendResponse(clientFD: clientFD, status: "404 Not Found", body: "")
        }
    }

    private func sendResponse(clientFD: Int32, status: String, body: String) {
        let bodyData = body.data(using: .utf8) ?? Data()
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var packet = header.data(using: .utf8) ?? Data()
        packet.append(bodyData)
        packet.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var written = 0
            while written < buffer.count {
                let n = Darwin.send(clientFD, base.advanced(by: written), buffer.count - written, 0)
                if n <= 0 { break }
                written += n
            }
        }
        _ = Darwin.shutdown(clientFD, SHUT_RDWR)
    }

    private func readUpTo(_ maxBytes: Int, from fd: Int32) -> Data {
        var data = Data()
        let bufferSize = 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while data.count < maxBytes {
            let chunkLimit = Swift.min(bufferSize, maxBytes - data.count)
            let n = buffer.withUnsafeMutableBufferPointer { ptr -> Int in
                Darwin.recv(fd, ptr.baseAddress, chunkLimit, 0)
            }
            if n <= 0 { break }
            data.append(buffer, count: n)
            if data.range(of: Data("\r\n\r\n".utf8)) != nil { break }
            if data.range(of: Data("\n\n".utf8)) != nil { break }
        }
        return data
    }

    public func waitForCallback() async throws -> URL {
        try await withTimeout(seconds: timeout, onTimeout: { Failure.timeout }) { [stream = callbacks.stream] in
            var iterator = stream.makeAsyncIterator()
            guard let received = try await iterator.next() else { throw Failure.cancelled }
            return received
        }
    }

    public func close() {
        callbacks.continuation.finish(throwing: Failure.cancelled)
        acceptSource.cancel()
    }

    deinit { close() }

    private static func firstRequestLine(from data: Data) -> String? {
        if let range = data.range(of: Data("\r\n".utf8)) {
            return String(data: data[..<range.lowerBound], encoding: .utf8)
        }
        if let lf = data.firstIndex(of: 0x0A) {
            return String(data: data[..<lf], encoding: .utf8)
        }
        return String(data: data, encoding: .utf8)
    }

    private static func requestTarget(from requestLine: String) -> String? {
        let parts = requestLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count >= 2, parts[0] == "GET" else { return nil }
        return String(parts[1])
    }

    private static func posixMessage(_ operation: String, _ code: Int32) -> String {
        "\(operation): \(String(cString: strerror(code))) (\(code))"
    }
}
