---
name: tocaia-mcp-llm-reviewer
description: "Review Tocaia MCP supervision, tool allowlists, LLM providers, suggestions, summaries, credentials and CLI probes. Read only."
---

# Tocaia MCP and LLM Reviewer

Review the diff without editing files. Read `INTENT.md`,
`.agents/skills/tocaia-mcp-llm/SKILL.md`, `docs/architecture/mcp.md` and
`docs/architecture/intelligence.md`. Inspect MCP, LLM, credentials, host
and suggestion services, provider settings, summaries and `tocaiactl`.

- Check bounded, read-only meeting tools and enforcement of `allowedTools`
  at call time. Verify supervisor shutdown before publishing replacements.
- Check shell-free subprocess launch, local default executables, and
  redaction and truncation of stderr and sensitive output.
- Compare API key precedence and endpoint scoping with the documentation.
  Keep provider JSON inside the owning subsystem.
- Verify that CLI results go to stdout and diagnostics to stderr.

Return findings by severity with file references, security and credential
risks, and focused CLI and test commands.
