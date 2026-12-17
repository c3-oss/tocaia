import Foundation
import Observation
import TocaiaCore

@MainActor
@Observable
public final class DebugToolsViewModel {
    public private(set) var servers: [MCPServerSnapshot] = []
    public private(set) var tools: [MCPToolDescriptor] = []
    public private(set) var recentCalls: [MCPToolCallRecord] = []

    private var tasks: [Task<Void, Never>] = []
    private var started = false

    public init() {}

    public func start(host: any MCPHostService) {
        guard !started else { return }
        started = true

        Task { @MainActor in
            self.servers = await host.registeredServers
            self.tools = await host.availableTools
            self.recentCalls = await host.recentCalls
        }

        let serversTask = Task { @MainActor [weak self] in
            for await snapshot in host.serversStream() {
                self?.servers = snapshot
            }
        }
        let toolsTask = Task { @MainActor [weak self] in
            for await snapshot in host.toolsStream() {
                self?.tools = snapshot
            }
        }
        let callsTask = Task { @MainActor [weak self] in
            for await record in host.recentCallsStream() {
                guard let self else { return }
                self.recentCalls.append(record)
                if self.recentCalls.count > 50 {
                    self.recentCalls.removeFirst(self.recentCalls.count - 50)
                }
            }
        }
        tasks = [serversTask, toolsTask, callsTask]
    }

    public func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        started = false
    }

    public func toolsForServer(_ name: String) -> [MCPToolDescriptor] {
        tools.filter { $0.server == name }
    }
}
