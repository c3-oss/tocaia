import SwiftUI
import TocaiaCore

struct MCPServersSettings: View {
    @Environment(AppState.self) private var app
    @State private var customServers: [MCPServerConfig] = []
    @State private var showAddSheet = false
    @State private var actionError: String?
    @State private var authorizing: String?

    var body: some View {
        Form {
            Section("settings.mcp.builtin") {
                ForEach(MCPDefaultConfigs.bootSet(), id: \.name) { server in
                    HStack(spacing: 8) {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text(server.name)
                            .font(.callout)
                            .fontWeight(.medium)
                        transportPill(server.transportKind)
                        Spacer()
                        Text(server.stdioTransport?.executableURL.lastPathComponent ?? "")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("settings.mcp.custom") {
                if customServers.isEmpty {
                    Text("settings.mcp.empty")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(customServers, id: \.name) { server in
                        customServerRow(server)
                    }
                }
            }

            HStack {
                Spacer()
                Button {
                    showAddSheet = true
                } label: {
                    Label("settings.mcp.add", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(authorizing != nil)
            }

            if let actionError {
                Text(actionError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .task {
            customServers = app.configStore.current.mcp.customServers
            for await config in app.configStore.stream() {
                customServers = config.mcp.customServers
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddMCPServerSheet(existingNames: existingNames) { newServer in
                guard authorizing == nil else { return }
                addServer(newServer)
                showAddSheet = false
            } onCancel: {
                showAddSheet = false
            }
        }
    }

    private func customServerRow(_ server: MCPServerConfig) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(server.name).font(.callout).fontWeight(.medium)
                    transportPill(server.transportKind)
                    if let summary = server.httpAuthSummary, summary != .none {
                        authPill(summary)
                    }
                }
                Text(serverSubtitle(server))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            if shouldShowAuthorize(server) {
                Button(authorizeLabel(for: server)) {
                    authorize(server: server.name)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(app.isStubMode || authorizing != nil)
            }
            Button {
                deleteServer(named: server.name)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .disabled(authorizing == server.name)
            .foregroundStyle(.red)
        }
        .padding(.vertical, 2)
    }

    private func serverSubtitle(_ server: MCPServerConfig) -> String {
        if let stdio = server.stdioTransport { return stdio.executableURL.path }
        if let http = server.httpTransport { return http.url.host() ?? "" }
        return ""
    }

    private func transportPill(_ kind: MCPTransportKind) -> some View {
        let key: LocalizedStringKey
        switch kind {
        case .stdio: key = "settings.mcp.transport.stdio"
        case .http:  key = "settings.mcp.transport.http"
        }
        return Text(key)
            .font(.caption2.monospaced())
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Color.secondary.opacity(0.18))
            .clipShape(Capsule())
    }

    private func authPill(_ summary: MCPAuthSummary) -> some View {
        let (key, color): (LocalizedStringKey, Color)
        switch summary {
        case .none:               (key, color) = ("settings.mcp.auth.not_authorized", .secondary)
        case .bearer:             (key, color) = ("settings.mcp.auth.bearer", .blue)
        case .oauthAuthorized:    (key, color) = ("settings.mcp.auth.authorized", .green)
        case .oauthExpired:       (key, color) = ("settings.mcp.auth.expired", .orange)
        case .oauthNotAuthorized: (key, color) = ("settings.mcp.auth.not_authorized", .orange)
        }
        return Text(key)
            .font(.caption2)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.18))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func shouldShowAuthorize(_ server: MCPServerConfig) -> Bool {
        guard let summary = server.httpAuthSummary else { return false }
        switch summary {
        case .oauthAuthorized, .oauthExpired, .oauthNotAuthorized: return true
        default: return false
        }
    }

    private func authorizeLabel(for server: MCPServerConfig) -> LocalizedStringKey {
        guard let summary = server.httpAuthSummary else {
            return "settings.mcp.authorize"
        }
        return summary == .oauthAuthorized
            ? "settings.mcp.reauthorize"
            : "settings.mcp.authorize"
    }

    private func authorize(server name: String) {
        guard !app.isStubMode, authorizing == nil else { return }
        authorizing = name
        actionError = nil
        Task {
            defer { authorizing = nil }
            do {
                try await app.authorizeMCPServer(name)
            } catch {
                actionError = String(describing: error)
            }
        }
    }

    private var existingNames: Set<String> {
        Set(MCPDefaultConfigs.bootSet().map { $0.name } + customServers.map { $0.name })
    }

    private func addServer(_ server: MCPServerConfig) {
        do {
            try app.configStore.update { config in
                config.mcp.customServers.append(server)
            }
            customServers = app.configStore.current.mcp.customServers
            actionError = nil
            let needsOAuth: Bool = {
                if case .http(let http) = server.transport, case .oauth = http.auth { return true }
                return false
            }()
            if needsOAuth && !app.isStubMode {
                authorize(server: server.name)
            } else {
                Task { await app.rebootMCP() }
            }
        } catch {
            actionError = String(
                format: String(localized: "settings.mcp.error.write_failed"),
                String(describing: error)
            )
        }
    }

    private func deleteServer(named name: String) {
        do {
            try app.configStore.update { config in
                config.mcp.customServers.removeAll { $0.name == name }
            }
            customServers = app.configStore.current.mcp.customServers
            actionError = nil
            Task { await app.rebootMCP() }
        } catch {
            actionError = String(
                format: String(localized: "settings.mcp.error.write_failed"),
                String(describing: error)
            )
        }
    }
}

private enum HTTPAuthMode: String, CaseIterable, Identifiable {
    case none, bearer, oauth
    var id: String { rawValue }
}

private struct AddMCPServerSheet: View {
    let existingNames: Set<String>
    let onAdd: (MCPServerConfig) -> Void
    let onCancel: () -> Void

    @State private var name: String = ""
    @State private var transport: MCPTransportKind = .stdio
    @State private var allowedToolsText = ""

    @State private var executable: String = ""
    @State private var argumentsText: String = ""
    @State private var environmentText: String = ""

    @State private var urlText: String = ""
    @State private var authMode: HTTPAuthMode = .none
    @State private var bearerToken: String = ""
    @State private var scopesText: String = ""
    @State private var clientIDText: String = ""
    @State private var clientSecretText: String = ""
    @State private var headersText: String = ""

    @State private var errorMessage: LocalizedStringKey?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("settings.mcp.add")
                .font(.title3).fontWeight(.semibold)

            Form {
                TextField("settings.mcp.form.name", text: $name,
                          prompt: Text("settings.mcp.form.name.placeholder"))
                Picker("settings.mcp.form.transport", selection: $transport) {
                    Text("settings.mcp.form.transport.stdio").tag(MCPTransportKind.stdio)
                    Text("settings.mcp.form.transport.http").tag(MCPTransportKind.http)
                }
                .pickerStyle(.segmented)
                TextField("settings.mcp.form.allowed_tools", text: $allowedToolsText)
                Text("settings.mcp.form.allowed_tools.hint")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Group {
                    if transport == .stdio {
                        stdioFields
                    } else {
                        httpFields
                    }
                }
            }
            .formStyle(.columns)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("common.cancel", role: .cancel) { onCancel() }
                    .keyboardShortcut(.escape, modifiers: [])
                Button("settings.mcp.form.save") { tryAdd() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: [.command])
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    @ViewBuilder
    private var stdioFields: some View {
        TextField("settings.mcp.form.executable", text: $executable,
                  prompt: Text("settings.mcp.form.executable.placeholder"))
        VStack(alignment: .leading, spacing: 4) {
            Text("settings.mcp.form.arguments").font(.callout)
            TextEditor(text: $argumentsText)
                .frame(height: 56)
                .font(.body.monospaced())
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                )
            Text("settings.mcp.form.arguments.hint")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("settings.mcp.form.environment").font(.callout)
            TextEditor(text: $environmentText)
                .frame(height: 56)
                .font(.body.monospaced())
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                )
            Text("settings.mcp.form.environment.hint")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var httpFields: some View {
        TextField("settings.mcp.form.url", text: $urlText,
                  prompt: Text("settings.mcp.form.url.placeholder"))
        Picker("settings.mcp.form.auth", selection: $authMode) {
            Text("settings.mcp.form.auth.none").tag(HTTPAuthMode.none)
            Text("settings.mcp.form.auth.bearer").tag(HTTPAuthMode.bearer)
            Text("settings.mcp.form.auth.oauth").tag(HTTPAuthMode.oauth)
        }
        .pickerStyle(.segmented)

        Group {
            switch authMode {
            case .none:
                EmptyView()
            case .bearer:
                SecureField(
                    "settings.mcp.form.bearer_token",
                    text: $bearerToken,
                    prompt: Text("settings.mcp.form.bearer_token.placeholder")
                )
            case .oauth:
                TextField("settings.mcp.form.client_id", text: $clientIDText,
                          prompt: Text("settings.mcp.form.client_id.placeholder"))
                SecureField("settings.mcp.form.client_secret", text: $clientSecretText,
                            prompt: Text("settings.mcp.form.client_secret.placeholder"))
                TextField("settings.mcp.form.scopes", text: $scopesText)
                VStack(alignment: .leading, spacing: 4) {
                    Text("settings.mcp.form.scopes.hint")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("settings.mcp.form.client_id.hint")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("settings.mcp.form.oauth.hint")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }

        VStack(alignment: .leading, spacing: 4) {
            Text("settings.mcp.form.headers").font(.callout)
            TextEditor(text: $headersText)
                .frame(height: 56)
                .font(.body.monospaced())
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                )
            Text("settings.mcp.form.headers.hint")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func tryAdd() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMessage = "settings.mcp.validation.name_required"
            return
        }
        guard !trimmedName.contains("/"), !trimmedName.contains(where: \.isWhitespace) else {
            errorMessage = "settings.mcp.validation.name_format"
            return
        }
        guard !existingNames.contains(trimmedName) else {
            errorMessage = "settings.mcp.validation.name_taken"
            return
        }

        switch transport {
        case .stdio:
            buildStdio(name: trimmedName)
        case .http:
            buildHTTP(name: trimmedName)
        }
    }

    private func buildStdio(name: String) {
        let trimmedExec = executable.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExec.isEmpty,
              FileManager.default.isExecutableFile(atPath: trimmedExec) else {
            errorMessage = "settings.mcp.validation.executable_missing"
            return
        }
        let args = argumentsText
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let env = parseKeyValueLines(environmentText)

        let server = MCPServerConfig(
            name: name,
            executableURL: URL(fileURLWithPath: trimmedExec),
            arguments: args,
            environment: env,
            allowedTools: allowedTools
        )
        onAdd(server)
    }

    private func buildHTTP(name: String) {
        let trimmedURL = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else {
            errorMessage = "settings.mcp.validation.url_required"
            return
        }
        guard let url = URL(string: trimmedURL) else {
            errorMessage = "settings.mcp.validation.url_invalid"
            return
        }

        let auth: MCPHTTPAuthConfig
        switch authMode {
        case .none:
            auth = .none
        case .bearer:
            let token = bearerToken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !token.isEmpty else {
                errorMessage = "settings.mcp.validation.bearer_required"
                return
            }
            auth = .bearer(token: token)
        case .oauth:
            let scopes = parseNames(scopesText)
            let clientID = clientIDText.trimmingCharacters(in: .whitespacesAndNewlines)
            let clientSecret = clientSecretText.trimmingCharacters(in: .whitespacesAndNewlines)
            auth = .oauth(MCPOAuthConfig(
                scopes: scopes.isEmpty ? nil : scopes,
                clientName: "Tocaia",
                clientID: clientID.isEmpty ? nil : clientID,
                clientSecret: clientSecret.isEmpty ? nil : clientSecret
            ))
        }

        let http = MCPHTTPTransportConfig(url: url, headers: parseKeyValueLines(headersText), auth: auth)
        guard http.isValidEndpoint else {
            errorMessage = "settings.mcp.validation.url_invalid"
            return
        }
        onAdd(MCPServerConfig(name: name, transport: .http(http), allowedTools: allowedTools))
    }

    private func parseKeyValueLines(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let key = String(parts[0]).trimmingCharacters(in: .whitespaces)
            let value = String(parts[1]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            result[key] = value
        }
        return result
    }

    private var allowedTools: Set<String>? {
        let names = parseNames(allowedToolsText)
        return names.isEmpty ? nil : names
    }

    private func parseNames(_ text: String) -> Set<String> {
        Set(
            text.split(whereSeparator: { $0 == "," || $0 == " " || $0.isNewline })
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        )
    }
}
