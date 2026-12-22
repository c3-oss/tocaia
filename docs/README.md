# Docs: Tocaia

Operational manual for the Tocaia project. The repository root has two
entry points: [`../INTENT.md`](../INTENT.md) for direction (the *why*)
and [`../README.md`](../README.md) for status and commands (the *what
runs today*). This `docs/` tree is the detailed guide for the *how* —
implementation, architecture, design, and AI-agent workflows.

## Hierarchy of truth

When documents disagree, use this order:

1. `../INTENT.md` - product direction, scope, and trade-offs. The gate every substantial proposal passes through.
2. `../README.md` - current status, command surface, and repository map.
3. `../AGENTS.md` - canonical operating guide for AI coding agents.
4. `README.md` and the rest of `docs/` - operational manual.
5. Source code - executable detail for current behavior.
6. `reference/` - background briefings and historical analysis.
7. `.agents/`, `.codex/` and `.claude/` - shared roles, skills, prompts, native definitions and hooks.

If your work needs to override `../INTENT.md` to make sense, you are
proposing a direction change. Surface that explicitly; don't do it
silently.

`reference/` preserves source thinking. It does not override the focused
architecture and design pages. Planning pages must label completed,
superseded, and open items when they no longer describe current code.

## Model benchmarks

The [Portuguese meeting benchmarks](development-models.md) cover 186
text decisions, 21 repeated audio replays, a question timer comparison
and live MCP checks. The [replay instructions](development-models.md#reproduce-the-audio-comparison)
use separate matrices for the provider presets and four Gemini models.

## Map

```text
docs/
├── README.md                    you are here: index and hierarchy
├── agents.md                    AI-agent orientation, skills, prompts, specialists
├── concepts.md                  shared vocabulary and product boundaries
├── usage.md                     running and exercising the current app
├── development.md               local workflow, config, CLI, extension points
├── development-models.md        model comparison and reproduction
├── implementation-plan.md        completed, superseded, and open implementation work
│
├── architecture/                how the app is structured
│   ├── README.md                architecture index and current data flow
│   ├── app-shell.md             SwiftUI scenes, AppDelegate, menu bar, panels
│   ├── core.md                  domain models, service protocols, live/stub composition
│   ├── audio-stt.md             live audio capture and OpenAI Realtime STT
│   ├── intelligence.md          live LLM suggestions plus target retrieval policy
│   ├── memory.md                SwiftData meeting memory and future search direction
│   ├── mcp.md                   stdio and HTTP tools and meeting policy
│   └── privacy-permissions.md   TCC, overlays, sharing topology, hide-all
│
├── design/                      product and visual design documentation
│   ├── README.md                design index
│   ├── product.md               product direction, principles, V1 scope
│   ├── surfaces.md              screen-by-screen surface specification
│   ├── mocks.md                 current PNG mock catalog
│   ├── mock-prompts.md          prompts for generating future mocks
│   └── mocks/                   PNG mock assets
│
└── reference/                   translated source briefings
    ├── README.md
    ├── product-design-v1.md
    ├── product-design-hig-brief.md
    └── technical-architecture-analysis.md
```

## Who reads what

**End user or tester**:

1. `../README.md` for build, launch, and current capabilities.
2. `usage.md` for windows, shortcuts, live/stub behavior, and environment variables.
3. `design/mocks.md` to compare expected surfaces.

**Contributor implementing services**:

1. `../AGENTS.md` for repository rules.
2. `architecture/README.md` for the implementation map.
3. The architecture page for the subsystem being changed.
4. `development.md` for local commands, config, and `tocaiactl`.

**Designer or UI implementer**:

1. `design/product.md` for product principles.
2. `design/surfaces.md` for per-surface behavior.
3. `architecture/app-shell.md` for SwiftUI/AppKit boundaries.
4. `design/mocks.md` and `design/mock-prompts.md` for visual references.

**AI agent**:

1. `../AGENTS.md` for canonical rules.
2. `agents.md` for specialist routing and skills.
3. `architecture/README.md` for current implementation.
4. The relevant architecture or design page only.

## Current status summary

Tocaia runs live services by default. Stub services remain available with
`TOCAIA_USE_STUBS=1`.

Implemented today:

- SwiftUI/AppKit shell with menu bar, unified Meeting Review window, Debug,
  Settings and a stack of suggestion cards.
- Microphone and system audio capture through `LiveAudioCaptureService`.
- OpenAI Realtime transcription through two source-specific sessions.
- LLM suggestions through an OpenAI-compatible Chat Completions endpoint.
- Meeting summaries, decisions, and action items at stop time.
- SwiftData meeting persistence.
- Local JSON config and credential storage at `~/.tocaia/config.json`.
- MCP over stdio and HTTP with explicit read-only meeting tools.
- Live permission probing for microphone, system audio and screen capture.
- Opt-in meeting screenshots with trigger phrases and local OCR.
- [Developer ID distribution](distribution.md) for Apple Silicon with Apple notarization.

Still target or partial:

- deterministic entity extraction and retrieval policy;
- write-free integration ranking and suppression policy;
- FTS-style search over meeting memory;
- ScreenCaptureKit audio fallback.

## Updating these docs

- Any code change that changes a public surface, protocol, model, command,
  shortcut, permission, config schema, or integration behavior should update
  the matching doc in the same PR.
- Architecture pages describe current code first, then target direction.
- Planning pages must mark completed, superseded, and open items.
- Product/design pages should keep visible UI copy in English.
- Do not add screenshots or mocks without documenting what state they
  represent.
- Markdown is rendered directly by GitHub; no site generator is assumed.
