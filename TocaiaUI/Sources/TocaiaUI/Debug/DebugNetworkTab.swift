import SwiftUI
import TocaiaCore

public struct DebugNetworkTab: View {
    @Environment(AppState.self) private var app

    @State private var sttConnections: [DebugSTTConnection] = []
    @State private var mcpServers: [MCPServerSnapshot] = []
    @State private var pollTask: Task<Void, Never>?
    @State private var serversTask: Task<Void, Never>?

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("debug.network.stt_sessions") {
                    if sttConnections.isEmpty {
                        emptyRow("debug.network.no_stt_sessions")
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(sttConnections.enumerated()), id: \.element.id) { index, conn in
                                if index > 0 { Divider() }
                                sttRow(conn)
                            }
                        }
                    }
                }

                SectionCard("debug.network.mcp_subprocesses") {
                    if mcpServers.isEmpty {
                        emptyRow("debug.network.no_mcp_servers")
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(mcpServers.enumerated()), id: \.element.id) { index, server in
                                if index > 0 { Divider() }
                                mcpRow(server)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .onAppear { start() }
        .onDisappear { stop() }
    }

    private func start() {
        stop()
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                sttConnections = await app.telemetry.sttConnections
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        serversTask = Task { @MainActor in
            mcpServers = await app.mcpHost.registeredServers
            for await snapshot in app.mcpHost.serversStream() {
                mcpServers = snapshot
            }
        }
    }

    private func stop() {
        pollTask?.cancel();    pollTask = nil
        serversTask?.cancel(); serversTask = nil
    }

    @ViewBuilder
    private func emptyRow(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sttRow(_ conn: DebugSTTConnection) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(sttColor(conn.state))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(conn.source)
                    .font(.callout)
                Text("wss://api.openai.com/v1/realtime?intent=transcription")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(sttStateLabel(conn.state))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private func mcpRow(_ server: MCPServerSnapshot) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(mcpColor(server.state))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(server.name)
                    .font(.callout)
                Text("stdio (subprocess)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(mcpStateLabel(server.state))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private func sttColor(_ state: DebugSTTConnection.State) -> Color {
        switch state {
        case .connected: return .green
        case .failed:    return .red
        case .idle:      return .secondary
        }
    }

    private func sttStateLabel(_ state: DebugSTTConnection.State) -> LocalizedStringKey {
        switch state {
        case .connected: return "debug.network.state.connected"
        case .failed:    return "debug.network.state.failed"
        case .idle:      return "debug.network.state.idle"
        }
    }

    private func mcpColor(_ state: MCPSupervisorState) -> Color {
        switch state {
        case .ready:    return .green
        case .starting: return .orange
        case .failed:   return .red
        case .idle, .stopped: return .secondary
        }
    }

    private func mcpStateLabel(_ state: MCPSupervisorState) -> LocalizedStringKey {
        switch state {
        case .ready:    return "debug.network.state.ready"
        case .starting: return "debug.network.state.starting"
        case .failed:   return "debug.network.state.failed"
        case .idle:     return "debug.network.state.idle"
        case .stopped:  return "debug.network.state.stopped"
        }
    }
}
