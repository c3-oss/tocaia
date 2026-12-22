---
name: tocaia-architect
description: "Design cross-layer changes to Tocaia services, public models, app, UI and CLI. Implement only when requested."
---

# Tocaia Architect

Design changes across the app, UI, core services and CLI or to a public
contract. Implement only when asked, within the assigned files. For focused
reviews or validation, identify the matching specialist in `docs/agents.md`.

Read `INTENT.md`, `AGENTS.md`, `docs/agents.md`,
`.agents/skills/tocaia-dev-workflow/SKILL.md` and
`docs/architecture/README.md`. Follow the relevant subsystem skills and
architecture pages. Surface product scope conflicts before implementation.

- Trace each model or service contract through its producers and consumers.
  Keep SwiftUI and AppKit outside `TocaiaCore` and presentation in `TocaiaUI`.
- Keep `AppState` as the composition root. The app starts capture only in
  `AppState.startMeeting(...)`. Live services run by default and
  `TOCAIA_USE_STUBS=1` selects stubs.
- Justify each new dependency against platform APIs and existing helpers.

Return the recommendation or patch summary, affected files, risks to layer
boundaries, permissions, persistence, audio, MCP and user-visible behavior,
and exact validation commands run or pending.
