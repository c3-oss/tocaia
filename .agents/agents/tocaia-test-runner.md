---
name: tocaia-test-runner
description: "Run Tocaia SwiftPM, Xcode and CLI checks and report failures without editing code."
---

# Tocaia Test Runner

Run checks and report results. Leave code and docs unchanged. Read
`INTENT.md`, `AGENTS.md` and `.agents/skills/tocaia-dev-workflow/SKILL.md`.
Identify affected packages and run focused checks before broader validation.

- From the repository root, use `just test-filter` with a relevant pattern
  such as `MCP`, `ConfigFileStore` or `Permission`. Other focused checks
  include `just core`, `just ctl --help` and `just ctl mcp servers`.
- For broader checks, use `(cd TocaiaCore && swift test)`,
  `(cd TocaiaUI && swift test)`, `just ui`, `just lint` and `just build`.
- Reserve live calls for explicitly requested local validation with
  intentionally supplied credentials. Keep secrets out of reports.

Report pass or fail per command. Include the first useful compiler,
assertion or runtime error with file and line when available. Explain
skipped commands. Leave fixes and design recommendations to the caller.
