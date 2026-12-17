---
name: tocaia-mcp-llm
description: MCP, LLM, credential, and tocaiactl rules for Tocaia. Use when changing LiveMCPHostService, MCP supervisors/configs, OpenAI-compatible LLM clients, LLMSuggestionService, MeetingSummarizer, credentials, or CLI probes.
---

# Tocaia MCP and LLM

Use this skill before changing MCP hosting, tool calls, LLM providers,
credentials, `LLMSuggestionService`, `MeetingSummarizer`, or `tocaiactl`.

The invariants below operationalize `INTENT.md` § *Principles*
(read-only by default, local by default), § *What tocaia is not*
(not write-capable), and § *Trade-offs that are intentional* (OpenAI
Realtime over local Whisper, JSON config over Keychain). Anything that
makes MCP write-capable, autonomous, or runtime-downloading is a
direction change.

## MCP invariants

`LiveMCPHostService` supervises MCP servers over stdio (`MCPStdioSupervisor`)
or HTTP (`MCPHTTPSupervisor`). Both conform to the internal `MCPSupervising`
actor protocol; the host stores them as `[String: any MCPSupervising]`.
HTTP servers may use `none`, `bearer(token)`, or full OAuth 2.1
(authorization_code + PKCE + DCR) auth.

Rules:

- Launch stdio servers with `Process`, never through a shell.
- Enforce `MCPServerConfig.allowedTools` inside `callTool` for both transports.
- `boot(configs:oauthURLOpener:)` must stop previous supervisors before
  publishing new ones.
- Default configs must not download at runtime. No `npx -y ...@latest`.
- `MCPDefaultConfigs.which(_:)` stays shell-free.
- stderr from stdio servers is redacted and truncated before reaching
  Debug UI.
- OAuth tokens persist inline in `~/.tocaia/config.json` under
  `mcp.custom_servers[name].http.auth.oauth.token_bundle` (same posture
  as `openai_api_key`).
- OAuth redirect URIs must be loopback HTTP (`http://127.0.0.1:<port>/...`);
  the SDK rejects custom URI schemes. Tocaia provides
  `LoopbackCallbackServer` (BSD sockets + GCD) for this.
- Tool failures are visible in debug and must not break a meeting.

Custom servers live in `~/.tocaia/config.json` under `mcp.custom_servers`.
Each entry carries a `type` discriminator (`stdio` or `http`); legacy
entries without `type` decode as `stdio`. After mutation, call
`AppState.rebootMCP()`.

## LLM path

`LLMSuggestionService` listens to final transcript segments, keeps a bounded
context window, debounces, and calls an OpenAI-compatible Chat Completions
endpoint. It builds a fresh client from current `LLMConfig` at flush time, so
provider or model changes can take effect without a service restart.

`MeetingSummarizer` runs at meeting stop. It asks the same provider style for
JSON containing decisions, action items, and a context brief.

Do not leak provider JSON into UI models. Normalize into core domain types.

## Credentials

User-controlled config and keys live in `~/.tocaia/config.json`. The file is
plain JSON with restrictive permissions by design.

API key precedence:

1. `--api-key`
2. `TOCAIA_<PROVIDER>_API_KEY`
3. `TOCAIA_LLM_API_KEY`
4. `~/.tocaia/config.json`

Never print raw keys. Mask key material in UI, logs, tests, fixtures, and
docs.

## tocaiactl

Use the CLI for fast smoke tests:

```bash
just ctl --help
just ctl mcp servers
just ctl mcp tools --server filesystem
just ctl mcp call --server filesystem --tool list_directory --args '{"path":"/tmp"}'
just ctl mcp probe --provider xai --prompt "create hello.txt"
just ctl llm complete --provider openai --prompt "ping"
just ctl creds set --provider llm --key -
```

Diagnostics go to stderr. Results go to stdout.

## Validation

Focused checks:

```bash
cd TocaiaCore && swift test --filter MCP
cd TocaiaCore && swift test
just ctl mcp servers
just ctl llm complete --provider openai --prompt ping
```

Only run provider calls when credentials are intentionally available in the
environment or config file.

## See also

- `INTENT.md` § *Principles* (read-only by default, local by default), § *What tocaia is not*, and the MCP / credentials lines in § *In scope (current)*.
- `docs/architecture/mcp.md`
- `docs/architecture/intelligence.md`
- `docs/development.md`
- `TocaiaCore/Sources/TocaiaCore/MCP/`
- `TocaiaCore/Sources/tocaiactl/`
