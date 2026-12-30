# Agent guide - Tocaia

This file is the canonical operating guide for AI coding agents working in
the Tocaia repository. Read `INTENT.md` first for product direction, scope,
and trade-offs — it is the gate every substantial proposal passes through.
`CLAUDE.md` points here to avoid duplicated guidance. Use `docs/agents.md`
for deeper lane selection, specialist agents, skills, and prompts.

Edit shared roles in `.agents/agents/`, skills in `.agents/skills/` and
prompts in `.agents/prompts/`. Keep names and descriptions aligned with
the native definitions in `.codex/agents/` and `.claude/agents/`.

## What this is

Tocaia is a native macOS meeting assistant built from
`Tocaia.xcworkspace`. It listens only after the user starts a meeting,
transcribes microphone and system audio, persists meeting memory, and
surfaces context-relevant suggestions.

For the *why* — the load-bearing central question, what tocaia
deliberately is and is not, and the postures behind the trade-offs —
see [`INTENT.md`](INTENT.md). This guide covers the *how*.

The repository has three layers:

```text
Tocaia.xcworkspace
├── Tocaia.xcodeproj        app target: @main, AppDelegate, assets, xcstrings, entitlements
├── Tocaia/                 thin app shell
├── TocaiaCore/             models, service protocols, audio, STT, LLM, MCP, persistence, CLI
├── TocaiaUI/               SwiftUI scenes, AppState, menu bar, windows, settings, hotkeys
└── docs/                   operational manual, architecture, design, agent orientation
```

Hard boundary rules:

- `TocaiaCore` imports no SwiftUI and no AppKit.
- `TocaiaUI` imports `TocaiaCore`; the app target imports `TocaiaUI`.
- Core Audio and persistence stay out of `TocaiaUI`.
- Visible UI strings live in `TocaiaUI` or `Tocaia/Localizable.xcstrings`.
- Domain models should stay `Sendable` and `Codable` where practical.

## Command surface

Use the root `.justfile`. Do not run raw `xcodebuild` for normal local
tasks unless a failure requires investigation.

```sh
just build       # Debug app build
just open        # build + open build/Build/Products/Debug/Tocaia.app
just clean       # remove build/ and package .build directories
just resolve     # resolve workspace SwiftPM packages
just core        # swift build inside TocaiaCore
just ui          # swift build inside TocaiaUI
just ctl ARGS    # run the tocaiactl debug CLI
just build-ctl   # release CLI binary at ./bin/tocaiactl
```

CI tests both packages, runs the checks exposed by `just lint` and
builds Release through `Tocaia.xcworkspace`, scheme `Tocaia`, with
`CODE_SIGNING_ALLOWED=NO`.

## Tests

Both `TocaiaCore` and `TocaiaUI` ship SwiftPM test targets. Run them with:

```sh
(cd TocaiaCore && swift test)
just test-filter MCPHostService
(cd TocaiaUI && swift test)
just lint
```

Tests use Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`).
Keep tests focused and use temporary directories or fixtures instead of real
user state such as `~/.tocaia/`.

Run `tocaiactl scenarios run`, `meeting run` and `matrix run` only for
explicitly requested local validation. They use live STT and chat
services and can incur costs. Use SwiftPM tests and
`fixtures generate-audio --provider stub` for offline validation.
Keep live commands out of CI.

`tocaiactl matrix run` executes a model × scenario grid, emits
`report.json` + `report.txt`, and `tocaiactl matrix view <report.json>`
opens an interactive SwiftTUI viewer for drill-down. Both consume the
same JSONL stream as `meeting run`; per-cell expectations live as
optional `fixtures/<scenario-id>.expectations.json` sidecars.

## Live versus stubs

`TocaiaUI.AppState` is `@MainActor @Observable` and owns services through
protocol-typed properties:

```swift
var audio: any AudioCaptureService
var transcript: any TranscriptService
var suggestions: any SuggestionService
var meetings: any MeetingStore
var suggestionFeedback: any SuggestionFeedbackStore
var telemetry: any DebugTelemetryStore
var permissions: any PermissionStore
var hideAll: any HideAllController
var mcpHost: any MCPHostService
var screenshotCapture: any ScreenshotCaptureService
```

Default development runs are live:

- `LiveAudioCaptureService`
- `RealtimeTranscriptService`
- `SwiftDataMeetingStore` for meetings and suggestion feedback
- `LLMSuggestionService`
- `MeetingSummarizer`
- `LiveMCPHostService`
- `LiveScreenshotCaptureService`
- `LivePermissionStore`

Set `TOCAIA_USE_STUBS=1` only for UI/demo work that must avoid live audio,
network, persistence, or subprocesses.

## Lifecycle rules

`Tocaia/TocaiaApp.swift` wires SwiftUI scenes. `Tocaia/AppDelegate.swift`
owns AppKit-only pieces: `SuggestionPanelController`, `HotkeyBinder`, and
async shutdown.

Audio capture must start only inside `AppState.startMeeting(...)`. It must
not start at app launch. The macOS microphone indicator must reflect real
meeting state.

`togglePause()` is a real pause. It suspends audio capture, STT frame
feeding, and LLM suggestion debounce so no audio frames reach OpenAI while
paused.

`stopMeeting()` and Quit share one shutdown. Stop capture before
draining STT and queued writes. Record capture end before summarizing
and preserve it during SwiftData finalization.

## Audio, STT, LLM

The live pipeline is:

```text
LiveAudioCaptureService
  -> 24 kHz mono S16LE PCM per source
  -> RealtimeTranscriptService
  -> OpenAIRealtimeTranscriptionClient for mic and system
  -> TranscriptSegment stream
  -> LLMSuggestionService
  -> SuggestionPanelController
```

Core Audio callbacks must not call actors, perform network work, write
SwiftData, or allocate heavily. Use the existing buffer and broadcast
patterns to leave the realtime context.

LLM calls are OpenAI-compatible chat completions. Provider JSON stays inside
the LLM subsystem and does not leak into UI models.

## MCP

`LiveMCPHostService` supervises MCP servers reachable via stdio
subprocess or HTTP (with no auth, static Bearer Token, or OAuth 2.1
authorization_code + PKCE). Key invariants:

- Supervisors conform to the internal `MCPSupervising` protocol;
  `MCPStdioSupervisor` handles stdio subprocesses, `MCPHTTPSupervisor`
  handles HTTP and HTTPS endpoints.
- Both supervisors enforce `MCPServerConfig.allowedTools` at the
  `callTool` boundary, before reaching the SDK.
- `meetingTools` and `callDuringMeeting` restrict automatic use to
  explicitly allowlisted read-only tools. Omitting `allowed_tools`
  leaves the server available for manual use only.
- `LiveMCPHostService` manages supervisor replacement. Launch OAuth
  authorization in response to a Settings action.
- `MCPDefaultConfigs.which(_:)` is shell-free.
- Default servers never download at runtime. No `npx -y ...@latest`.
- stderr from stdio servers is redacted and truncated before entering
  Debug UI.

Custom MCP servers live in `~/.tocaia/config.json` under
`mcp.custom_servers`. Entries carry a `type` discriminator (`stdio` or
`http`); legacy entries without `type` decode as `stdio`. OAuth tokens
(access + refresh) and DCR-issued `client_id` persist inline under the
server's `http.auth.oauth` object — same posture as `openai_api_key`.
The OAuth flow listens on a loopback HTTP port
(`http://127.0.0.1:<port>/callback`) via BSD sockets + GCD; the SDK
rejects custom URI schemes per RFC. After changing custom servers,
call `AppState.rebootMCP()`.

## Configuration and credentials

User config and API keys live in `~/.tocaia/config.json`, created with
`0600` permissions inside a `0700` directory. The file is plain JSON by
design because ad-hoc-signed dev builds churn Keychain ACLs.

`ConfigFileStore` serializes disk edits under an advisory lock.
Use an in-memory store for stubs and ephemeral overrides.

The GUI reads keys from config. CLI flags and environment variables
override saved values for the selected endpoint. CLI transcription uses
`TOCAIA_OPENAI_API_KEY` or `credentials.openai_api_key`. Chat keys
are scoped to origins. See [credential resolution](docs/development.md#credential-resolution)
for provider-specific rules.

Never commit `.env`, `~/.tocaia/config.json`, token logs, screenshots with
keys, or test fixtures containing credentials.

## Debug CLI

Use `tocaiactl` for MCP, LLM, and credential smoke tests:

```sh
just ctl --help
just ctl mcp servers
just ctl mcp tools --server filesystem
just ctl mcp call --server filesystem --tool list_allowed_directories --args '{}'
just ctl mcp probe --provider xai
just ctl llm complete --provider openai --prompt "ping"
just ctl creds get --provider llm
```

Diagnostics go to stderr. Results go to stdout.

## Documentation expectations

Update docs in the same change when altering:

- public service protocols;
- domain models;
- scene or window behavior;
- shortcuts;
- permission behavior;
- MCP behavior;
- credential/config behavior;
- user-visible command behavior.

Entry-point and architecture docs must describe current code. Planning docs
may describe target work, but must label completed, superseded, and open
items clearly.

Write docs in the present tense and state *what is*, not *what is not*.
When behavior moves from X to Y, the docs describe Y — never "instead of X,
it now does Y". Past behavior and the reasons for a change live in commit
history and PR descriptions, not in the docs.

If a change touches anything in `INTENT.md` § *In scope (current)* or
§ *Out of scope, intentionally*, surface that explicitly — it is a
direction conversation, not just a feature.

## Style and dependencies

Use Swift 6 conventions and four-space indentation. Prefer existing local
helpers and platform APIs over new dependencies. Current external
dependencies are:

- `sindresorhus/KeyboardShortcuts`
- `modelcontextprotocol/swift-sdk`
- `swift-argument-parser`
- `rensbreur/SwiftTUI` — links into the `tocaiactl` executable only, for
  the `matrix view` interactive report viewer.

Do not add cross-platform UI frameworks or web runtimes.

## Comments

Default to writing no comments. Identifiers and types should carry the
meaning; let the code speak.

Add a comment **only** when the *why* is non-obvious and a future reader
would otherwise be confused:

- A workaround tied to a specific platform/API quirk
  (`CGPreflightScreenCaptureAccess` caches at process launch).
- A subtle invariant the type signature does not express (must run on
  main actor because `NSWindow.isVisible` is main-isolated).
- A non-obvious algorithmic or ordering choice.
- A hidden constraint from an external system (macOS < 14.4 has no
  process taps).

Do **not** write comments that:

- Restate what well-named identifiers already say.
- Describe what the next line(s) of code do.
- Reference past PRs, issues, tickets, fixes, or specific callers
  ("added for X", "used by Y", "fixes #123"). PR descriptions and
  `git blame` are the home for that.
- Apologise, philosophise, or trail off into TODOs without a concrete
  action.

Docstrings are allowed but follow the same discipline: keep them short
and say *what a thing is for*, not how it works internally. Do not
narrate implementation a reader can already see in the body.

Style: one short line. Collapse multi-paragraph doc blocks. Place the
comment immediately above the line it explains. If you find yourself
writing more than one line, you are usually explaining *what* — delete
or rewrite to explain *why* in fewer words.

Record *decisions* — why an approach was chosen over the alternatives —
in the relevant markdown doc, not in code. Apply the same rule to commits
and pull requests: the *why* belongs in the PR description; keep the code
itself clean.

## Issues, pull requests and the board

Use the [`project-board`](.agents/skills/project-board/SKILL.md) skill when work
is asked for, found, started, blocked, handed over or finished. It has the
format of issues and pull requests, the labels and the cards on the board named
in `.github/board`. Merge only when the owner says so explicitly.

## Commits and pull requests

Write commit messages in English. Do not commit unless the operator
explicitly asks.

### Commit conventions

- Split work into multiple commits grouped by logical context (feature,
  refactor, docs, version bump, etc.). Do not combine unrelated changes
  into a single commit.
- Stage and commit only files the operator explicitly asked for. If the
  working tree contains other modified or untracked files, stop and ask
  before staging or committing them.

### Subject line

Use one imperative sentence in sentence case. Start with a strong verb
that names the change. This repository does **not** use
`type(scope): description` prefixes (`feat:`, `fix:`, etc.).

Common verbs in recent history:

| Verb | Use for |
|------|---------|
| Add | New feature, file, tab, CLI command, test |
| Fix | Bug fix or regression |
| Bump | Version bump (`MARKETING_VERSION` or app version) |
| Update | Docs or status refresh without a new feature |
| Move / Migrate / Replace | Refactor or backend swap |
| Wire / Make / Stop / Redact | Behavioral or pipeline change |
| Document | Docs-only addition |

Examples from this repository:

```text
Add tocaiactl debug CLI with mcp/llm/creds subcommands
Fix OpenAI chat client concurrency
Bump MARKETING_VERSION to 0.2.1
Update docs for live audio, runtime, and architecture status
Dismiss the menubar popover before navigating to another window
```

### Body

Small or obvious changes can use the subject line alone. Larger changes
should add a body that explains:

1. **Problem** — what was wrong or missing, with user-visible symptoms
   when relevant.
2. **Solution** — what changed and why this approach was chosen.
3. **Wire-up** — bullet list of touched layers (domain, store, service,
   UI, l10n, docs) when the diff spans multiple modules.
4. **Out of scope** — follow-up work deliberately left for later.
5. **Refs** — external doc or issue links when the fix depends on
   provider behavior or upstream discussion.

Version bumps and one-line fixes usually need no body. Feature commits
that cross `TocaiaCore` and `TocaiaUI` typically do.

### Pull requests

PRs should include a concise summary, linked issues when applicable,
verification commands, and screenshots or screen recordings for visible UI
changes.
