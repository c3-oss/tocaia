# For AI agents

You are an AI agent working in the Tocaia repository. This page is the
long-form orientation. It complements [`../INTENT.md`](../INTENT.md)
(the source of direction and trade-offs) and
[`../AGENTS.md`](../AGENTS.md) (the short canonical operating guide).

## Hierarchy of truth

When documents disagree, the higher source wins:

1. `../INTENT.md` - product direction, scope, and trade-offs. The gate every substantial proposal passes through.
2. `../README.md` - current product status, command surface, repository map.
3. `../AGENTS.md` - canonical agent operating rules.
4. `README.md` and the rest of `docs/` - operational manual.
5. Source code - executable detail for current behavior.
6. `reference/` - background briefings and historical analysis.
7. `.agents/`, `.codex/` and `.claude/` - shared roles, skills, prompts, native definitions and hooks.

If your work needs to override `../INTENT.md` to make sense, you are
proposing a direction change. Surface that explicitly; don't do it
silently.

If code and docs disagree, fix the docs or report the drift. Do not write
new behavior into user-facing docs before the code supports it.

## Decision checklist

Before writing code or documentation:

**First — the INTENT gates:**

1. Did you read [`../INTENT.md`](../INTENT.md) end-to-end? It is short on
   purpose. Don't skim.
2. Does the change make the central question (*what do I need right now
   to participate well in this meeting?*) easier to answer **without
   breaking flow**? Both clauses are load-bearing. A faster answer that
   steals focus is a regression.
3. Does it preserve everything in INTENT § *In scope (current)*? Don't
   quietly remove something that runs today.
4. Does it touch anything in INTENT § *Out of scope, intentionally*? If
   yes, you owe an explicit reason and probably a direction-change
   conversation.
5. Does it fit INTENT § *How I think when I code*? Platform first; three
   call sites or it's not a helper; live services in development; no
   feature flag where a delete would do.

**Then — the structural invariants:**

6. Does the change preserve the three-layer split between app target,
   `TocaiaUI`, and `TocaiaCore`?
7. Does it keep audio capture tied to an explicit meeting start?
8. Does it keep user-facing state on `@MainActor` and realtime audio work off
   actors, networking, SwiftData, and heavy allocation paths?
9. Does it preserve the live/stub boundary in `AppState`?
10. Does it keep integrations read-only unless the operator explicitly changes
    product scope?
11. Does it avoid leaking credentials, provider JSON, or raw tool payloads into
    UI models, logs, docs, or tests?
12. Does it update the matching docs for public protocols, models, windows,
    permissions, shortcuts, config, or command behavior?

If any answer is uncertain, gather more source context before editing.
If any answer is uncomfortable, write the discomfort down before writing
the code. That discomfort is usually the right design feedback.

## Per-area starting points

### Repository workflow

- Read `../AGENTS.md`.
- Read `development.md`.
- Skill: `.agents/skills/tocaia-dev-workflow/SKILL.md`.
- Specialist agent: `tocaia-architect`.

### App shell and UI

- Read `architecture/app-shell.md`.
- Read `design/surfaces.md`.
- Source starts in `Tocaia/TocaiaApp.swift`,
  `Tocaia/AppDelegate.swift`, and `TocaiaUI/Sources/TocaiaUI/`.
- Skill: `.agents/skills/tocaia-ui-shell/SKILL.md`.
- Specialist agent: `tocaia-ui-reviewer`.

### Audio and STT

- Read `architecture/audio-stt.md`.
- Source starts in `TocaiaCore/Sources/TocaiaCore/Services/LiveAudioCaptureService.swift`,
  `TocaiaCore/Sources/TocaiaCore/Services/RealtimeTranscriptService.swift`,
  `TocaiaCore/Sources/TocaiaCore/Audio/`, and
  `TocaiaCore/Sources/TocaiaCore/STT/`.
- Skill: `.agents/skills/tocaia-audio-stt/SKILL.md`.
- Specialist agent: `tocaia-audio-stt-reviewer`.

### LLM suggestions and summaries

- Read `architecture/intelligence.md`.
- Source starts in `TocaiaCore/Sources/TocaiaCore/Services/LLMSuggestionService.swift`,
  `TocaiaCore/Sources/TocaiaCore/LLM/`, and
  `TocaiaCore/Sources/TocaiaCore/Services/LLMConfigStore.swift`.
- Skill: `.agents/skills/tocaia-mcp-llm/SKILL.md`.
- Specialist agent: `tocaia-mcp-llm-reviewer`.

### MCP

- Read `architecture/mcp.md`.
- Source starts in `TocaiaCore/Sources/TocaiaCore/Services/MCPHostService.swift`,
  `TocaiaCore/Sources/TocaiaCore/MCP/`, and
  `TocaiaCore/Sources/tocaiactl/Commands/MCPCommand.swift`.
- Skill: `.agents/skills/tocaia-mcp-llm/SKILL.md`.
- Specialist agent: `tocaia-mcp-llm-reviewer`.

### Persistence and configuration

- Read `architecture/memory.md` and `development.md`.
- Source starts in `TocaiaCore/Sources/TocaiaCore/Persistence/`,
  `TocaiaCore/Sources/TocaiaCore/Services/SwiftDataMeetingStore.swift`,
  and `TocaiaCore/Sources/TocaiaCore/Persistence/ConfigFileStore.swift`.
- Skill: `.agents/skills/tocaia-persistence-config/SKILL.md`.
- Specialist agent: `tocaia-architect`.

### Validation harness (fixtures, scenarios, terminal meeting and matrices)

- Read `development.md` § *Meeting-audio fixtures*, § *Scenario
  harness*, § *Terminal meeting emulator*.
- Source starts in `TocaiaCore/Sources/TocaiaCore/Fixtures/`,
  `TocaiaCore/Sources/TocaiaCore/Audio/FileAudioCaptureService.swift`,
  `TocaiaCore/Sources/TocaiaCore/Scenarios/`,
  `TocaiaCore/Sources/TocaiaCore/Meeting/`,
  `TocaiaCore/Sources/TocaiaCore/Matrix/` and the matching
  `TocaiaCore/Sources/tocaiactl/Commands/{Fixtures,Scenarios,Meeting,Matrix}Command.swift`.
- Skill: `.agents/skills/tocaia-validation-harness/SKILL.md`.
- Specialist agent: `tocaia-harness-reviewer`.
- Slash command (Claude Code): `/tocaia-fixture` — briefing →
  `MeetingScript`/`Scenario` JSON → audio.
- Skill: `.agents/skills/tocaia-matrix-test/SKILL.md` — run a model ×
  scenario matrix over existing fixtures and render comparative tables
  and bar charts.
- Slash command (Claude Code): `/tocaia-matrix` — run a model × scenario
  matrix (generating missing fixtures via `/tocaia-fixture`) and render
  the comparison.

Use SwiftPM and `fixtures generate-audio --provider stub` offline.
Run scenarios, terminal meetings and matrices only for explicitly
requested local validation. They use live STT and chat even when the
input WAV contains stub tones.

#### Meeting lifecycle

`TocaiaUI.AppState` exposes observable main-actor state and coordinates
GUI persistence and summarization. `TocaiaCore.MeetingCoordinator` is
an actor that drives the validation harness and emits `MeetingEvent`
values. Both use `AudioCaptureService`, `TranscriptService` and
`SuggestionService`. The GUI checks audio availability before starting
STT. The file harness subscribes before starting services and starts
audio after STT.

Keep pause, failed resume and shutdown behavior aligned. Test lifecycle
changes in both suites. See [core](architecture/core.md) for ordering.

### Documentation

- Read `README.md` first to understand the docs hierarchy.
- Check every command, path, and implementation claim against source.
- Skill: `.agents/skills/tocaia-dev-workflow/SKILL.md`.
- Specialist agent: `tocaia-docs-reviewer`.

## Specialist agents

Each specialist has one role in `.agents/agents/<name>.md` with a YAML
name and description. Keep these fields in sync with the native definitions
in `.codex/agents/<name>.toml` and `.claude/agents/<name>.md`. Both load
the role from the repository root. Tool access, skill preloading and
reasoning effort belong in the native definitions.

`.codex/config.toml` enables agents with two concurrent threads per session.
Codex specialists inherit the session model.

| Agent | Scope | Writes code? | Read first |
| --- | --- | --- | --- |
| `tocaia-architect` | Cross-layer design, service protocols, public models, app/core/ui boundaries | yes | `AGENTS.md`, `tocaia-dev-workflow` |
| `tocaia-audio-stt-reviewer` | Audio capture, realtime STT, pause/backpressure, Core Audio safety | no | `tocaia-audio-stt`, `architecture/audio-stt.md` |
| `tocaia-ui-reviewer` | SwiftUI/AppKit shell, menu bar, windows, suggestion panel, settings, localization | no | `tocaia-ui-shell`, `design/surfaces.md` |
| `tocaia-mcp-llm-reviewer` | MCP supervision, tool allowlists, LLM providers, credentials, `tocaiactl` | no | `tocaia-mcp-llm`, `architecture/mcp.md` |
| `tocaia-docs-reviewer` | Drift between docs, source, README, and agent guidance | no | this file, `docs/README.md` |
| `tocaia-test-runner` | Focused validation commands and concise failure reports | no | `tocaia-dev-workflow` |
| `tocaia-harness-reviewer` | TTS fixtures, scenario assertions, terminal meeting emulator, matrices, harness CLI | no | `tocaia-validation-harness`, `development.md` harness sections |

If one subsystem changes, use the matching reviewer. If a change spans
subsystems or public boundaries, use `tocaia-architect` first.

## Skills

Reusable skills live in `.agents/skills/`. The `.claude/skills` symlink
points to that directory.

- `tocaia-dev-workflow` - repository orientation, command selection,
  validation lanes, dependency and documentation expectations.
- `tocaia-audio-stt` - live capture, OpenAI Realtime transcription,
  pause semantics, Core Audio rules, telemetry.
- `tocaia-ui-shell` - SwiftUI/AppKit split, `AppState`, scenes, menu bar,
  suggestion panel, hotkeys, localization.
- `tocaia-mcp-llm` - MCP subprocess supervision, tool allowlists,
  OpenAI-compatible LLM providers, credentials, `tocaiactl`.
- `tocaia-persistence-config` - SwiftData meeting memory, config file,
  permissions, local credential trade-offs.
- `tocaia-validation-harness` - TTS audio fixtures, scenario
  assertions, terminal meeting emulator, model matrices and the matching
  `tocaiactl` subcommands.
- `tocaia-matrix-test` - compare models across scenarios and interpret
  matrix reports.

## Prompts

Task-shaped prompts live in `.agents/prompts/`:

- `audio-stt-change.md` - checklist for audio capture and realtime STT work.
- `mcp-llm-change.md` - checklist for MCP, LLM, credentials, and CLI probes.
- `ui-surface-change.md` - checklist for UI behavior, windows, shortcuts,
  localization, and screenshots.
- `release-check.md` - pre-tag release validation aligned with GitHub Actions.
- `tocaia-fixture-from-brief.md` - turn a natural-language meeting
  briefing into a validated `MeetingScript`/`Scenario` JSON and render
  audio via `tocaiactl fixtures`.

## Slash commands

Claude Code-only commands live in `../.claude/commands/`:

- `/tocaia-fixture <briefing> [--language pt-BR|en-US] [--provider
  stub|openai] [--scenario]` - expands a natural-language briefing
  into a `MeetingScript` (or full `Scenario`) JSON, validates it
  against the schema, and runs `tocaiactl fixtures generate-audio`.
  This command defaults to spoken audio. The shared prompt
  `.agents/prompts/tocaia-fixture-from-brief.md` defaults to offline tones.
- `/tocaia-matrix` runs a requested model comparison and summarizes the
  results using `tocaia-matrix-test`.

## What you should never silently do

- Drift from `../INTENT.md` § *In scope (current)* or § *Out of scope,
  intentionally* without surfacing the conflict.
- Move, rename, or restructure `../INTENT.md` without updating every
  reference (`../README.md`, `../AGENTS.md`, `../CLAUDE.md`,
  `README.md`, this file, the SessionStart hook in
  `../.claude/settings.json`, shared roles, skills and prompts under
  `../.agents/`, and commands in `../.claude/commands/`).
- Start audio capture at app launch.
- Move Core Audio, persistence, networking, or provider DTOs into `TocaiaUI`.
- Import SwiftUI or AppKit from `TocaiaCore`.
- Store secrets in docs, fixtures, logs, screenshots, or committed config.
- Add a dependency without documenting why the platform or existing helpers
  are insufficient.
- Edit generated package resolution files casually. The Xcode workspace
  `Package.resolved` is authoritative.
- Bypass tests, hooks, or CI with flags such as `--no-verify`.
- Force-push to `master`.
- Describe planned behavior as current behavior in `README.md` or
  architecture docs.

If one of those is required, report the conflict before making the change.

## When documentation is the work

Documentation changes must be grounded in source. Verify:

- commands exist in `.justfile` or workflows;
- paths exist in the repository;
- implementation claims match source;
- prose states what the code does now, in the present tense — not what it
  no longer does;
- planning pages are labeled as completed, superseded, or open;
- docs are in English;
- links resolve relative to the page where they appear.

Use `tocaia-docs-reviewer` for drift checks when the change is primarily
documentation.
