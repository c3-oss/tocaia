# MCP integrations

## Supervisor model

`LiveMCPHostService` manages one `MCPSupervising` actor per server
through the [MCP Swift SDK](https://github.com/modelcontextprotocol/swift-sdk).
`MCPStdioSupervisor` launches an executable through `Process` and pipes.
`MCPHTTPSupervisor` handles HTTP transport with optional bearer or
OAuth credentials. Use HTTPS for remote servers. HTTPS and loopback
HTTP accept authentication. Other HTTP endpoints require anonymous
access, empty custom headers and a URL without a query. All endpoints
exclude credentials in the URL.

Reboot and shutdown disconnect pending handshakes and stop ready
servers gracefully. Only the latest boot can publish supervisors.
Stdio restarts and tool calls are bounded.

Tool discovery uses the server’s handshake timeout and caps the result
at 32 pages and 512 tools. Invalid pagination, including a repeated
cursor, fails discovery. Both transports recheck configured tool
allowlists at the call boundary. A change to access policy or endpoint
blocks dispatch through stale server configurations.

## Meeting tools

`MCPHostService.meetingTools` limits the tools offered to the model.
`callDuringMeeting` checks the policy again before execution.

- The tool name must be explicitly listed for that server in
  `allowed_tools`.
- The tool needs a supported read operation or an affirmative read-only
  hint. Destructive hints and mutation verbs exclude it. The filter
  recognizes word boundaries after acronyms and numbers, so it rejects
  `readHTTPDelete` and `readHTTP2Delete` even with a read-only hint.
- A server without an allowlist is available for manual calls only.
  `tocaiactl mcp call` respects an allowlist when present. A tool error
  yields a nonzero exit status.

These checks rely on the server implementation. Review the executable
or endpoint, effective file permissions and exposed tools before use.
Read access can disclose data to the configured chat provider.

## Meeting links

Successful automatic tool results contribute up to 25 distinct HTTP(S)
links from the first 32,768 characters. `MCPToolResult.meetingLinks`
skips URLs containing credentials and removes queries and fragments.
`LLMSuggestionService` sends the links directly to the active recorder
while listening. Tool telemetry carries status and timing.

## Default servers

`MCPDefaultConfigs.bootSet()` looks up available local executables
without invoking a shell. Both built-ins have explicit read-only lists.

| Server | Launch | Allowlist |
| --- | --- | --- |
| `filesystem` | `npx --no-install @modelcontextprotocol/server-filesystem` | `filesystemReadOnlyTools` |
| `ripgrep` | `mcp-ripgrep` | `ripgrepReadOnlyTools` |

`TOCAIA_MCP_NOTES_DIR` selects the default notes root, falling back to
`~/Documents`. Use a dedicated directory for material approved for
retrieval. The CLI’s `mcp probe` uses a separate temporary directory
or an explicit `--scratch-dir` and the filesystem read-only list.

## Custom servers

Entries live in `mcp.custom_servers` in `~/.tocaia/config.json`.
`type` selects `stdio` or `http` and defaults to `stdio` when omitted.
In **Settings → MCP servers**, enter comma- or space-separated tool
names under **Read-only tools** for automatic use. Leaving the field
blank keeps the server manual. After Settings changes the server list,
`AppState.rebootMCP()` applies the new configuration.

### OAuth flow

Boot and reboot support silent use and refresh of stored OAuth tokens.
Explicit authorization in Settings opens the system browser and requests
the configured scopes. `MCPAuthorizer` uses authorization code with
PKCE, a loopback callback at `http://127.0.0.1:<port>/callback` and
dynamic client registration when needed. **Add server** remains
disabled while authorization is in progress.

`ConfigFileTokenStorage` persists access and refresh tokens and the
client ID under the server’s `http.auth.oauth` object. Authorization
results apply only while the corresponding server configuration still
matches. After a 401 the client treats the access token as expired.
It retains the refresh token for another attempt in the same session
after a transient failure or when the provider omits a replacement.
Without a refresh token, use explicit authorization in Settings.
Stub sessions use in-memory config and disable external authorization.

## Target retrieval tools

The following examples illustrate proposed retrieval interfaces.

### Markdown search

```json
{
  "tool": "markdown.search",
  "input": {
    "query": "string",
    "filters": {
      "project": "string?",
      "tags": ["string"],
      "modified_after": "date?"
    },
    "limit": 5
  },
  "output": {
    "hits": [
      {
        "uri": "string",
        "title": "string",
        "snippet": "string",
        "score": "number",
        "anchors": ["string"]
      }
    ]
  }
}
```

### GitHub PR lookup

```json
{
  "tool": "github.lookup_pr",
  "input": {
    "repo": "owner/name",
    "number": 4821
  },
  "output": {
    "title": "string",
    "state": "open|closed|merged",
    "url": "string",
    "author": "string",
    "updated_at": "date",
    "summary": "string",
    "labels": ["string"]
  }
}
```

### Jira issue lookup

```json
{
  "tool": "jira.lookup_issue",
  "input": {
    "key": "ABC-123"
  },
  "output": {
    "key": "ABC-123",
    "title": "string",
    "status": "string",
    "assignee": "string?",
    "url": "string",
    "updated_at": "date",
    "summary": "string"
  }
}
```

### Filesystem context

```json
{
  "tool": "filesystem.read_context",
  "input": {
    "ref": "string",
    "max_bytes": 20000
  },
  "output": {
    "path": "string",
    "content": "string",
    "truncated": "boolean"
  }
}
```

## Debug records

Debug telemetry reports server status, tool names, timing and outcomes.
Stdio diagnostics pass through redaction and truncation before display.
Keep credentials, raw tool arguments and returned content private.
