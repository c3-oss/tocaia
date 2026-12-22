# Tocaia MCP/LLM Change Prompt

Use this prompt when planning or reviewing a change to MCP, LLM suggestions,
meeting summaries, credentials, or `tocaiactl`.

1. Read `INTENT.md` (especially § *Principles* — read-only by default,
   local by default — § *What tocaia is not* — not write-capable — and
   the MCP / LLM / credentials lines in § *In scope (current)*). Then
   read `AGENTS.md`, `.agents/skills/tocaia-mcp-llm/SKILL.md`,
   `docs/architecture/mcp.md`, and `docs/architecture/intelligence.md`.
2. Identify the exact public contract affected:
   - MCP server config;
   - MCP process supervision;
   - tool allowlist;
   - LLM provider config;
   - API key resolution;
   - suggestion prompt;
   - meeting summary prompt;
   - CLI command behavior.
3. For MCP changes, verify:
   - no shell invocation;
   - no runtime downloads;
   - `allowedTools` is enforced at call time;
   - reboot stops old supervisors;
   - stderr and tool payloads are redacted/truncated.
4. For LLM changes, verify:
   - provider JSON stays inside the LLM subsystem;
   - suggestions are bounded, debounced, and interruptible;
   - meeting summaries parse into domain `Decision` and `ActionItem` values;
   - missing keys degrade without crashing.
5. For credentials, verify API key precedence:
   - `--api-key`;
   - `TOCAIA_<PROVIDER>_API_KEY`;
   - `TOCAIA_LLM_API_KEY`;
   - `~/.tocaia/config.json`.
6. Update docs and CLI help if behavior changes.
7. Run focused validation:

   ```bash
   cd TocaiaCore && swift test --filter MCP
   cd TocaiaCore && swift test
   just ctl --help
   just ctl mcp servers
   ```

Report:

- security impact;
- credential-handling impact;
- CLI compatibility impact;
- whether the change touches `INTENT.md` § *In scope (current)* or
  § *Out of scope, intentionally* (and if so, the explicit reason — a
  write-capable MCP, runtime downloads, or Keychain storage all qualify);
- validation commands and results.

For deeper review, invoke `tocaia-mcp-llm-reviewer`.
