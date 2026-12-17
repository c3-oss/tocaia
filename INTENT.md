# tocaia — INTENT

> The soul of the project. Read this end-to-end before proposing anything
> substantial. Architecture, surfaces, and command details live in
> `docs/`; this file does not duplicate them, and they do not override
> it.

---

## Why tocaia exists

Meetings ask things of me that I can't always carry in my head. The PR
number we discussed last week. The Jira ticket someone mentioned in
passing. The decision we made three months ago that quietly contradicts
what is being proposed right now. The repo I half-remember opening when
the new hire asked where to start.

When I notice the gap mid-conversation, the cost of closing it is high:
Cmd-Tab away, search Slack or GitHub, lose the thread, come back ten
seconds late, hope nobody noticed. By the time I'm back, the moment that
needed the answer has moved on.

I wanted to answer one question without breaking the flow of the
meeting:

> **What do I need *right now* to participate well in this conversation?**

That is the load-bearing question. Everything around it earns its place
by making *that* easier to answer — quietly, peripherally, and without
asking me to look away from the call.

What tocaia is *not* trying to be is a meeting platform, a note-taking
app, or a residential transcript browser that happens to listen.

tocaia exists to make the answer to that one question cheap.

---

## The central question rules everything

Every decision in this project gets weighed against the central question
and a second clause that is just as load-bearing: *without breaking
flow*.

A suggestion that's correct but pulls focus is worse than no suggestion.
A summary that takes thirty seconds to produce after stop is fine; a
window that flashes during the meeting is not. A faster pipeline that
adds a sound is a regression. A richer card that needs me to read three
paragraphs to act on it is a regression.

If a feature, an abstraction, a library, a window, or a documentation
page doesn't help me participate better in the meeting I'm currently
in, it is a candidate for cutting. When I'm in doubt, I return to the
question.

---

## What tocaia is

- A **silent technical secretary** for macOS meetings — present,
  precise, calm, technical, aware of when to stay quiet.
- **Native macOS.** SwiftUI + AppKit, SF Symbols, semantic colors,
  built for macOS Tahoe. No Electron, no cross-platform shell, no web
  runtime.
- **Menu-bar-first.** A regular Dock app with a persistent menu-bar
  extra. Windows open on demand; closing them all keeps the app alive
  and listening when it should.
- **Listens only when asked.** Audio capture starts inside
  `AppState.startMeeting(...)`, never at launch. The macOS microphone
  indicator reflects real meeting state.
- **Two audio sources, one transcript.** `LiveAudioCaptureService`
  captures the microphone through `AVAudioEngine` and system audio
  through a Core Audio process tap. Both stream as 24 kHz mono S16LE
  PCM into separate OpenAI Realtime transcription sessions.
- **One way to actively speak: the suggestion card.** The card is
  peripheral, glanceable, dismissible, and non-focus-stealing. It is
  the only moment when tocaia interrupts.
- **Three layers, hard split.** `Tocaia/` is the thin app shell.
  `TocaiaUI/` owns SwiftUI + AppKit + `AppState` (the composition
  root). `TocaiaCore/` owns domain models, services, audio, STT, LLM,
  MCP, persistence, and the `tocaiactl` CLI — and knows nothing of
  SwiftUI or AppKit.
- **Live by default.** The app boots real services unless
  `TOCAIA_USE_STUBS=1` is set. Stubs exist for UI screenshots and
  hands-off demos, not as the development surface.
- **Local-first.** Meeting memory lives in SwiftData on this machine.
  Config and credentials live in `~/.tocaia/config.json`. Nothing
  syncs anywhere by default.
- **Bounded read-only MCP.** `LiveMCPHostService` supervises stdio
  subprocesses and HTTP servers. Meetings use explicitly allowlisted
  read-only tools. Built-in servers use local executables and redact
  stderr before display.

The name comes from Portuguese *tocaia* — an ambush, a hideout, the
posture of someone lying in wait, listening from the shadows for the
right moment to act. Spelled toca**IA**, it also carries the
artificial-intelligence at the tail: "IA" is Portuguese for AI. The
app does both — it waits, it listens, and when the moment arrives, it
speaks once.

---

## What tocaia is not

- **Not a residential note-taking app.** The card speaks once and
  disappears. The Meeting Review window and debug panel open on demand.
  The default state is a menu-bar icon.
- **Not a transcript exporter or chat replayer.** Transcript segments
  are a means; the answer to the central question is the end. tocaia
  doesn't ship CSV/Parquet/JSON dumps of conversations.
- **Not a continuous-vision assistant.** No screen scanning between
  meetings, no ambient OCR, no always-on context. Vision is limited to
  meeting-bound, trigger-phrase screenshot capture that gates on the
  same meeting boundary audio does.
- **Not write-capable.** MCP is read-only by design. No file edits, no
  PR comments, no Slack messages, no calendar writes. If the product
  ever needs to write something, that is a direction change, not a
  feature flag.
- **Not multi-user, not multi-device.** No accounts, no teams, no
  organizations, no cloud sync. The schema reflects today's reality
  (single user, single Mac), not tomorrow's.
- **Not a heavy-local-STT app.** No bundled Whisper model. OpenAI
  Realtime carries the latency, accuracy, and battery profile I want
  today.
- **Not a guarantee that overlays are invisible to screen sharing.** I
  can't promise floating cards are excluded from full-display capture.
  The product's strategy is topological (share a tab or a specific
  window when possible; keep tocaia on another display when possible;
  hide-all is instant), not magical.
- **Not a place where credentials go through Keychain — yet.** Ad-hoc
  development signing thrashes Keychain ACLs every rebuild. Plain JSON
  at `~/.tocaia/config.json` with `0600` permissions inside a `0700`
  directory is the trade-off until signing stabilizes.

---

## Principles

1. **Calm > complete.** Silence is a feature. The menu-bar icon is the
   default state. A red dot, a sound, a window that steals focus is
   always wrong.
2. **Audio only when asked.** Capture starts inside
   `AppState.startMeeting(...)`, never at launch. The OS microphone
   indicator must reflect real meeting state.
3. **Pause is a real pause.** `togglePause()` stops audio capture,
   suspends STT frame feeding, and suspends LLM debounce. No audio
   frames reach OpenAI while paused.
4. **Hard layer split.** `TocaiaCore` knows nothing of SwiftUI or
   AppKit. `TocaiaUI` is presentation only. Core Audio, persistence,
   networking, and provider DTOs stay out of UI.
5. **`AppState` is the composition root.** One main-actor `@Observable`
   wires every service. No parallel roots, no service locators.
6. **Live by default.** Real services run unless `TOCAIA_USE_STUBS=1`
   is set. Stubs are for screenshots, not for development.
7. **Read-only by default.** MCP tools are allowlisted, bounded, and
   subprocess-supervised. Default servers never download at runtime
   — no `npx -y …@latest`.
8. **Local by default.** Meeting memory, config, and credentials all
   live under `~/.tocaia/`. Nothing leaves the machine without an
   explicit network call to OpenAI or to a server the user configured.
9. **Transparent capture.** Listening, sending, degraded, and paused
   modes must be obvious. The debug panel is a trust surface, not a
   troubleshooting afterthought.
10. **One key to disappear.** Hide-all (`Control-Option-Command-H`) is
    sacred. It dismisses windows and floating cards immediately,
    without depending on network, STT, or LLM state.
11. **Native to the bone.** SF Symbols, semantic colors, system
    typography, native materials. If SwiftUI provides the component,
    start there.
12. **English everywhere.** Commits, user copy, docs, and code
    comments. Visible strings live in `TocaiaUI` or
    `Tocaia/Localizable.xcstrings`.

---

## In scope (current)

What runs today, and what every change should preserve unless it
explicitly proposes a direction shift:

- **App shell.** Regular Dock app + persistent menu-bar extra + popover
  + Meeting Review window for live sessions and history + cards +
  debug panel + permission onboarding + settings.
- **Audio capture.** `LiveAudioCaptureService` covering microphone
  (`AVAudioEngine`) and system audio (Core Audio process tap), 24 kHz
  mono S16LE PCM per source.
- **STT.** `RealtimeTranscriptService` with separate
  `OpenAIRealtimeTranscriptionClient` sessions for mic and system
  audio.
- **LLM suggestions.** `LLMSuggestionService` over OpenAI-compatible
  Chat Completions. Provider JSON stays inside the LLM subsystem.
- **Summaries at stop.** `MeetingSummarizer` extracts decisions,
  action items, and context when `stopMeeting()` runs, then finalizes
  the meeting in SwiftData.
- **Meeting memory.** `SwiftDataMeetingStore` persists meetings,
  transcript segments, decisions, action items, and summary context.
  Partial and final segments upsert on id.
- **MCP host.** `LiveMCPHostService` supervises stdio subprocesses
  (`MCPStdioSupervisor`) and HTTP(S) endpoints (`MCPHTTPSupervisor`)
  with optional Bearer Token or full OAuth 2.1 authorization_code +
  PKCE. Both enforce `MCPServerConfig.allowedTools` at the `callTool`
  boundary. Meetings use explicitly allowlisted read-only tools.
  Stderr from stdio servers is redacted and truncated before
  reaching debug UI. OAuth tokens persist inline in
  `~/.tocaia/config.json` alongside other credentials.
- **Config + credentials.** `~/.tocaia/config.json` (`0600` in a
  `0700` directory) is the source of truth for LLM and TTS provider,
  base URL, and model (`llm.{provider_id, base_url, model}`,
  `tts.{provider_id, base_url, model}`) and for credentials
  (`openai_api_key`, `llm_api_key`). CLI flags and environment variables
  can override saved settings. Chat keys are scoped to endpoint origins.
- **Visual context capture.** A meeting-bound, toggle-gated
  trigger-phrase screenshot + OCR pipeline (90 s cooldown, captures
  stored under `~/.tocaia/screenshots`). It runs only during a meeting,
  never between meetings.
- **Permissions.** `LivePermissionStore` probes microphone, system
  audio, and screen capture.
- **Hide-all.** `Control-Option-Command-H` dismisses windows and
  floating cards immediately.
- **Debug CLI.** `tocaiactl` (`mcp`, `llm`, `creds`, `fixtures`,
  `scenarios`, `meeting`, `matrix` subcommands) for smoke testing and
  end-to-end validation without launching the GUI.

---

## Out of scope, intentionally

These aren't "missing." They are choices — some forever, some until
they earn their way in.

- **Continuous screen vision / ambient OCR.** Vision gates on a
  meeting boundary or it doesn't ship.
- **Heavy local STT.** No bundled Whisper, no on-device speech model
  in the binary today.
- **Write-capable integrations / autonomous agent behavior.** MCP
  stays read-only. The card suggests; it doesn't act.
- **Multi-user, organizations, teams, accounts, sharing.** Single
  user, single Mac. The schema reflects that.
- **Cloud sync of meeting memory.** Meetings stay local. If you want
  them elsewhere, the raw SwiftData store is on disk.
- **Promises that overlays survive screen-share capture.** The
  strategy is topological; the product doesn't pretend cards are
  invisible to capture.
- **Cross-platform clients.** No iOS, no iPadOS, no Windows, no Linux,
  no web client. macOS only.
- **Transcript replay / conversation editing.** Memory is for
  retrieval and summary, not for re-litigating what happened.
- **Keychain storage of credentials.** Dev signing thrashes ACLs;
  plain JSON with restrictive permissions is the trade-off until that
  changes.
- **Cross-platform UI frameworks, web runtimes, custom rendering
  layers.** SwiftUI and AppKit are enough.
- **A residential window.** The default surface is the menu bar. A
  window that wants to stay open is a window that has lost the plot.

If any of these starts hurting, we revisit. Not before.

---

## How I think when I code

When I'm working on tocaia, the rules in my head:

- **Reach for the platform first.** Foundation, AVFoundation, Core
  Audio, SwiftData, SwiftUI, AppKit, KeyboardShortcuts. A new external
  dependency must measurably beat what the platform already gives me.
- **Don't pre-abstract.** Three call sites or it stays inline. One
  call site is not a helper; two is a coincidence.
- **Don't widen a protocol for an imagined caller.** Widen it the day
  a real one shows up.
- **Live services are the development surface.** Don't add a mock
  where a fake works. Stubs are for screenshots and hands-off demos.
- **Core Audio callbacks are sacred.** No actor `await`, no SwiftData,
  no networking, no heavy allocation. Leave the realtime context via
  the existing buffer and broadcast patterns.
- **Provider DTOs stay inside the subsystem that owns them.** OpenAI
  JSON, MCP wire payloads, and any future provider data never leak
  into UI models, logs, or doc snippets.
- **Domain models stay `Sendable` and `Codable` where practical.**
  Extra plumbing is preferable to relaxing those.
- **English in commits, copy, docs, and comments.** Sentence-case
  commit subjects; no `feat:` / `fix:` prefixes.
- **Docs describe current code.** Planning pages label completed,
  superseded, and open work explicitly. Don't write tomorrow's
  behavior into today's docs.
- **Small finished beats large half-finished.** A one-commit feature
  that ships beats a five-commit scaffold that doesn't.

If you're an agent reading this and you find yourself wanting to add a
config flag, a strategy interface, a registry, or a "future-proof"
abstraction, push back on yourself. Three call sites or it doesn't
ship.

---

## Trade-offs that are intentional

These are not failures of imagination. They are postures I deliberately
took, and they should be defended unless something explicit makes me
revisit them.

- **OpenAI Realtime STT, not local Whisper.** Cloud latency, accuracy,
  and battery beat a bundled model today. The pipeline is built to
  swap; the default isn't.
- **JSON config at `~/.tocaia/config.json`, not Keychain.** Ad-hoc
  development signing thrashes Keychain ACLs every rebuild.
  Restrictive filesystem permissions are the trade-off until signing
  stabilizes.
- **SwiftData over CoreData.** Simpler model definitions and faster
  iteration for V1. The store lives at `~/Library/Application
  Support/Tocaia/store.sqlite`. Confirmed corruption triggers quarantine
  under `store.sqlite.broken-<UUID>`. Other open failures preserve the
  disk store and surface temporary in-memory storage.
- **Menu bar + on-demand windows, not a residential window.** The
  product is peripheral by default. A window that wants to live on
  screen is a different product.
- **MCP read-only and bounded.** The product is a participant aid,
  not a meeting CRUD agent. Tool allowlists are enforced inside the
  supervisor, not at a higher layer that can be bypassed.
- **Single-user, single-device.** No accounts, no cloud sync, no team
  features. If the product ever needs them, that is a direction
  change.
- **Sentence-case commits without conventional-commits prefixes.**
  Imperative verb up front. A body when the change crosses
  `TocaiaCore` and `TocaiaUI`. Otherwise the subject alone.

---

## Direction

- **UX direction.** Calm, peripheral, native. The card speaks once,
  glanceably, and disappears. Windows are for inspection and control,
  not for residence. If a visual decision draws more attention than
  the meeting, it is wrong.
- **Architecture direction.** Three layers, one composition root
  (`AppState`), one config file (`~/.tocaia/config.json`), one debug
  CLI (`tocaiactl`). Public service protocols live in `TocaiaCore`
  and accept both live and stub implementations side by side.
- **Simplicity direction.** When in doubt, stop. The project should
  not need a cross-platform abstraction, a microservice mesh, a
  bundled local model, or a plugin marketplace. If you find yourself
  reaching for any of those, you have wandered.

---

## How to use this document

You're an agent (human or AI) about to propose something — a feature,
a refactor, a dependency bump, a doc edit, a new MCP server. Before
you write the change:

1. **Did you read this whole file?** It is short on purpose. Don't
   skim.
2. **Does the change make the central question easier to answer
   *without breaking flow*?** Both clauses are load-bearing. A faster
   answer that steals focus is a regression.
3. **Does it preserve everything in *In scope (current)*?** Don't
   quietly remove something that is running today.
4. **Does it touch anything in *Out of scope, intentionally*?** If
   yes, you owe an explicit reason and probably a direction-change
   conversation.
5. **Does it fit *How I think when I code*?** Platform first. Three
   call sites or it's not a helper. Live services in development. No
   feature flag where a delete would do.

If any of those answers is uncomfortable, write the discomfort down
before writing the code. That discomfort is usually the right design
feedback.

For operational details — repository layout, build commands, audio
pipeline, MCP host behavior, suggestion service, persistence schema,
release packaging — see `AGENTS.md` (short repo guide) and `docs/`
(operational manual). For agent routing, specialist agents, skills,
and prompts, see `docs/agents.md`.
