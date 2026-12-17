import Foundation
import os
import System
@preconcurrency import Darwin
import MCP

public actor MCPStdioSupervisor: MCPSupervising {
    public nonisolated let config: MCPServerConfig
    public private(set) var state: MCPSupervisorState = .idle
    public private(set) var tools: [MCPToolDescriptor] = []
    public private(set) var lastError: String?

    private let telemetry: any MCPTelemetry
    private let log: Logger

    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var client: MCP.Client?
    private var stderrTask: Task<Void, Never>?
    private var transportFileDescriptors: ClosableFileDescriptors?
    private var restartHistory: [Date] = []

    public init(config: MCPServerConfig, telemetry: any MCPTelemetry) {
        self.config = config
        self.telemetry = telemetry
        self.log = Logger(subsystem: "app.tocaia.Tocaia", category: "mcp.\(config.name)")
    }

    public func start() async throws {
        switch state {
        case .ready, .starting:
            return
        case .idle, .failed, .stopped:
            break
        }

        state = .starting
        tools = []
        lastError = nil

        guard let stdio = config.stdioTransport else {
            let message = "stdio supervisor received non-stdio transport"
            state = .failed("launch_failed: \(message)")
            lastError = message
            telemetry.recordLifecycle(server: config.name, event: .failed("launch_failed: \(message)"))
            throw MCPSupervisorError.launchFailed(message)
        }

        let proc = Process()
        proc.executableURL = stdio.executableURL
        proc.arguments = stdio.arguments
        proc.environment = stdio.environment

        let stdin = Pipe()
        let stdout = Pipe()
        let stderr = Pipe()
        proc.standardInput = stdin
        proc.standardOutput = stdout
        proc.standardError = stderr

        proc.terminationHandler = { [weak self] terminated in
            let exitCode = terminated.terminationStatus
            Task { [weak self] in
                await self?.handleProcessExit(terminated, exitCode: Int(exitCode))
            }
        }

        do {
            try proc.run()
        } catch {
            let message = MCPStderrRedactor.redact(error.localizedDescription)
            state = .failed("launch_failed: \(message)")
            lastError = message
            telemetry.recordLifecycle(server: config.name, event: .failed("launch_failed: \(message)"))
            throw MCPSupervisorError.launchFailed(message)
        }

        self.process = proc
        self.stdinPipe = stdin
        self.stdoutPipe = stdout
        self.stderrPipe = stderr

        telemetry.recordLifecycle(server: config.name, event: .launched)
        log.debug("subprocess launched pid=\(proc.processIdentifier, privacy: .public)")

        startStderrCapture(pipe: stderr)

        let inputRawFD = dup(stdout.fileHandleForReading.fileDescriptor)
        guard inputRawFD >= 0 else {
            throw await transportFailure(operation: "dup stdout pipe", errnoCode: errno)
        }
        let outputRawFD = dup(stdin.fileHandleForWriting.fileDescriptor)
        guard outputRawFD >= 0 else {
            let errnoCode = errno
            _ = Darwin.close(inputRawFD)
            throw await transportFailure(operation: "dup stdin pipe", errnoCode: errnoCode)
        }

        let transportFDs = ClosableFileDescriptors(inputRawFD, outputRawFD)
        transportFileDescriptors = transportFDs

        let inputFD = FileDescriptor(rawValue: inputRawFD)
        let outputFD = FileDescriptor(rawValue: outputRawFD)
        let transport = StdioTransport(input: inputFD, output: outputFD)
        let mcpClient = MCP.Client(name: "Tocaia", version: bundleShortVersion())
        self.client = mcpClient

        do {
            _ = try await withTimeout(
                seconds: config.handshakeTimeout,
                onTimeout: { MCPSupervisorError.handshakeTimeout },
                onTimeoutCleanup: { [transportFDs, mcpClient] in
                    transportFDs.closeAll()
                    await mcpClient.disconnect()
                }
            ) {
                try await mcpClient.connect(transport: transport)
            }
        } catch {
            guard process === proc else { throw CancellationError() }
            let reason = error is MCPSupervisorError ? "handshake_timeout" : "connect_failed"
            await fail("handshake_failed", reason: reason)
            throw error
        }

        guard process === proc else { throw CancellationError() }
        do {
            try await refreshTools()
        } catch {
            guard process === proc else { throw CancellationError() }
            await fail("tools_list_failed", reason: (error as? MCPSupervisorError)?.description ?? "discovery_failed")
            throw error
        }

        guard process === proc else { throw CancellationError() }
        state = .ready
        telemetry.recordLifecycle(server: config.name, event: .ready(toolCount: tools.count))
    }

    private func transportFailure(operation: String, errnoCode: CInt) async -> MCPSupervisorError {
        let reason = Self.posixErrorMessage(operation: operation, errnoCode: errnoCode)
        await fail("transport_failed", reason: reason)
        return .transport(reason)
    }

    private func fail(_ phase: String, reason: String) async {
        let detail = "\(phase): \(reason)"
        state = .failed(detail)
        lastError = reason
        telemetry.recordLifecycle(server: config.name, event: .failed(detail))
        await dispose(graceful: false)
    }

    public func stop(graceful: Bool = true) async {
        guard state != .stopped else { return }
        state = .stopped
        await dispose(graceful: graceful)
        telemetry.recordLifecycle(server: config.name, event: .stopped)
    }

    private func dispose(graceful: Bool) async {
        let oldProcess = process
        let oldClient = client
        let descriptors = transportFileDescriptors
        process = nil
        client = nil
        transportFileDescriptors = nil
        tools = []
        stderrTask?.cancel()
        stderrTask = nil
        stdinPipe = nil
        stdoutPipe = nil
        stderrPipe = nil
        await oldClient?.disconnect()
        descriptors?.closeAll()
        if let oldProcess { await terminateProcess(oldProcess, graceful: graceful) }
    }

    public func callTool(_ name: String, arguments: [String: MCP.Value]?) async throws -> MCPToolResult {
        try await performToolCall(name, arguments: arguments, client: client, telemetry: telemetry)
    }

    public func refreshTools() async throws {
        guard let client else { return }
        let discovered = try await discoverTools(client: client)
        guard self.client === client else { throw CancellationError() }
        tools = discovered
    }

    private func handleProcessExit(_ terminated: Process, exitCode: Int) async {
        guard process === terminated else { return }
        if state == .starting {
            await client?.disconnect()
            return
        }
        guard state == .ready else { return }
        state = .idle
        let name = config.name
        telemetry.recordLifecycle(server: name, event: .crashed(reason: "exit_\(exitCode)"))
        await dispose(graceful: false)
        guard state == .idle else { return }

        let now = Date()
        restartHistory = restartHistory.filter { now.timeIntervalSince($0) < config.restartWindow }
        guard restartHistory.count < config.maxRestarts else {
            state = .failed("restart_limit")
            lastError = "restart_limit_after_\(restartHistory.count)_attempts"
            telemetry.recordLifecycle(server: name, event: .failed("restart_limit"))
            return
        }
        restartHistory.append(now)

        let attempt = restartHistory.count
        let backoff = min(30.0, pow(2.0, Double(attempt)) * 0.5)
        telemetry.recordLifecycle(server: name, event: .restartScheduled(delay: backoff))
        try? await Task.sleep(nanoseconds: UInt64(backoff * 1_000_000_000))
        guard state == .idle else { return }
        do {
            try await start()
        } catch {
            log.error("MCP server restart failed")
        }
    }

    private func terminateProcess(_ proc: Process, graceful: Bool) async {
        guard proc.isRunning else { return }
        if graceful {
            proc.terminate()
            for _ in 0..<30 {
                if !proc.isRunning { return }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        if proc.isRunning {
            kill(proc.processIdentifier, SIGKILL)
            for _ in 0..<10 {
                if !proc.isRunning { return }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    private func startStderrCapture(pipe: Pipe) {
        let handle = pipe.fileHandleForReading
        let telemetry = self.telemetry
        let serverName = config.name
        stderrTask = Task.detached(priority: .utility) {
            var buffer = Data()
            while !Task.isCancelled {
                let chunk: Data
                do {
                    chunk = try handle.read(upToCount: 4096) ?? Data()
                } catch {
                    return
                }
                if chunk.isEmpty {
                    if !buffer.isEmpty, let line = Self.stringForStderr(buffer) {
                        telemetry.recordStderr(server: serverName, line: line)
                    }
                    return
                }
                buffer.append(chunk)
                while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                    let lineData = buffer[..<newlineIndex]
                    buffer = buffer[(newlineIndex + 1)...]
                    if let line = Self.stringForStderr(Data(lineData)) {
                        telemetry.recordStderr(server: serverName, line: line)
                    }
                }
                if buffer.count > 64 * 1024 {
                    buffer.removeFirst(buffer.count - 32 * 1024)
                }
            }
        }
    }

    private static func stringForStderr(_ data: Data) -> String? {
        guard !data.isEmpty else { return nil }
        let trimmed = data.prefix(2 * 1024)
        guard let s = String(data: trimmed, encoding: .utf8) else { return nil }
        let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        return MCPStderrRedactor.redact(cleaned)
    }

    private static func posixErrorMessage(operation: String, errnoCode: CInt) -> String {
        "\(operation): \(String(cString: strerror(errnoCode))) (\(errnoCode))"
    }

    private func bundleShortVersion() -> String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
}

private final class ClosableFileDescriptors: @unchecked Sendable {
    private let lock = NSLock()
    private var fileDescriptors: [CInt]

    init(_ fileDescriptors: CInt...) {
        self.fileDescriptors = fileDescriptors
    }

    func closeAll() {
        let descriptors: [CInt]
        lock.lock()
        descriptors = fileDescriptors
        fileDescriptors.removeAll()
        lock.unlock()

        for descriptor in descriptors where descriptor >= 0 {
            _ = Darwin.close(descriptor)
        }
    }
}

