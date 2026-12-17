import SwiftUI
import TocaiaCore

public struct DebugToolsTab: View {
    @Environment(AppState.self) private var app
    @State private var model = DebugToolsViewModel()
    @State private var expanded: Set<String> = []

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if model.servers.isEmpty {
                    emptyState
                } else {
                    serversCard
                    recentCallsCard
                }
            }
            .padding(20)
        }
        .onAppear {
            model.start(host: app.mcpHost)
        }
        .onDisappear {
            model.stop()
        }
    }

    private var emptyState: some View {
        SectionCard("debug.tools.registered") {
            VStack(spacing: 8) {
                Image(systemName: "wrench.adjustable")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("debug.tools.empty")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("debug.tools.empty.hint")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
        }
    }

    private var serversCard: some View {
        SectionCard("debug.tools.registered") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(model.servers.enumerated()), id: \.element.id) { index, server in
                    if index > 0 { Divider() }
                    serverRow(server)
                }
            }
        }
    }

    private var recentCallsCard: some View {
        SectionCard("debug.tools.recent_calls") {
            if model.recentCalls.isEmpty {
                Text("debug.tools.no_recent_calls")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.recentCalls.reversed().enumerated()), id: \.element.id) { index, call in
                        if index > 0 { Divider() }
                        toolCallRow(call)
                    }
                }
            }
        }
    }

    private func serverRow(_ server: MCPServerSnapshot) -> some View {
        let isExpanded = expanded.contains(server.name)
        let serverTools = model.toolsForServer(server.name)
        let origin = app.mcpServerOrigin(server.name)
        let allowed = app.mcpServerAllowedTools(server.name)
        let transport = app.mcpServerTransportKind(server.name)
        let authSummary = app.mcpServerHTTPAuthSummary(server.name)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if isExpanded {
                    expanded.remove(server.name)
                } else {
                    expanded.insert(server.name)
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                    Text(server.name)
                        .font(.system(.callout, design: .monospaced))
                    originPill(origin)
                    if let transport { transportPill(transport) }
                    if let authSummary, authSummary != .none {
                        authPill(authSummary)
                    }
                    Spacer()
                    readOnlyPill
                    allowlistPill(allowed)
                    statePill(server.state)
                    Text("\(server.toolCount)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let lastError = server.lastError, server.state.isFailureLike {
                Text(lastError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .padding(.bottom, 8)
                    .padding(.leading, 22)
            }

            if isExpanded {
                if serverTools.isEmpty {
                    Text("debug.tools.no_tools_exposed")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 10)
                        .padding(.leading, 22)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(serverTools) { tool in
                            HStack(spacing: 8) {
                                Image(systemName: "circle.fill")
                                    .font(.system(size: 4))
                                    .foregroundStyle(.tertiary)
                                Text(tool.name)
                                    .font(.system(.caption, design: .monospaced))
                                if let desc = tool.description, !desc.isEmpty {
                                    Text("·")
                                        .foregroundStyle(.tertiary)
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                Spacer()
                            }
                        }
                    }
                    .padding(.leading, 22)
                    .padding(.bottom, 10)
                }
            }
        }
    }

    private func toolCallRow(_ call: MCPToolCallRecord) -> some View {
        HStack(spacing: 12) {
            Text(timeFormatter.string(from: call.startedAt))
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
            Text("\(call.server).\(call.tool)")
                .font(.system(.callout, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .truncationMode(.tail)
            Circle().fill(call.ok ? Color.green : Color.red).frame(width: 8, height: 8)
            Text("\(call.latencyMS) ms")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func statePill(_ state: MCPSupervisorState) -> some View {
        let (label, color) = state.pillStyle
        Text(label)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func originPill(_ origin: AppState.MCPServerOrigin) -> some View {
        let (label, color): (LocalizedStringKey, Color) = {
            switch origin {
            case .default: return ("debug.tools.origin.default", .secondary)
            case .custom:  return ("debug.tools.origin.custom", .blue)
            }
        }()
        return Text(label)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private var readOnlyPill: some View {
        Text("debug.tools.read_only")
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.green.opacity(0.12))
            .foregroundStyle(Color.green)
            .clipShape(Capsule())
    }

    private func transportPill(_ kind: MCPTransportKind) -> some View {
        let key: LocalizedStringKey
        switch kind {
        case .stdio: key = "debug.tools.transport.stdio"
        case .http:  key = "debug.tools.transport.http"
        }
        return Text(key)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.purple.opacity(0.15))
            .foregroundStyle(Color.purple)
            .clipShape(Capsule())
    }

    private func authPill(_ summary: MCPAuthSummary) -> some View {
        let info = authPillInfo(summary)
        return Text(info.0)
            .font(.caption2)
            .fontWeight(.medium)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(info.1.opacity(0.15))
            .foregroundStyle(info.1)
            .clipShape(Capsule())
    }

    private func authPillInfo(_ summary: MCPAuthSummary) -> (LocalizedStringKey, Color) {
        switch summary {
        case .none:               return ("", .secondary)
        case .bearer:             return ("debug.tools.auth.bearer", .blue)
        case .oauthAuthorized:    return ("debug.tools.auth.oauth_ok", .green)
        case .oauthExpired:       return ("debug.tools.auth.oauth_expired", .orange)
        case .oauthNotAuthorized: return ("debug.tools.auth.oauth_failed", .red)
        }
    }

    @ViewBuilder
    private func allowlistPill(_ allowed: Set<String>?) -> some View {
        if let allowed {
            Text("debug.tools.allowlist_n \(allowed.count)")
                .font(.caption2)
                .fontWeight(.medium)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.15))
                .foregroundStyle(Color.orange)
                .clipShape(Capsule())
        } else {
            Text("debug.tools.allowlist_open")
                .font(.caption2)
                .fontWeight(.medium)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.secondary.opacity(0.12))
                .foregroundStyle(.secondary)
                .clipShape(Capsule())
        }
    }

    private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}

private extension MCPSupervisorState {
    var pillStyle: (String, Color) {
        switch self {
        case .idle:      return ("idle", .secondary)
        case .starting:  return ("starting", .orange)
        case .ready:     return ("ready", .green)
        case .failed:    return ("failed", .red)
        case .stopped:   return ("stopped", .secondary)
        }
    }

    var isFailureLike: Bool {
        if case .failed = self { return true }
        return false
    }
}
