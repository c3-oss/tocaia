# Architecture

How Tocaia is structured today and where target work still remains.

## Current module layout

```text
Tocaia
├── Tocaia/                      thin app target
│   ├── TocaiaApp.swift          SwiftUI App and scene wiring
│   ├── AppDelegate.swift        AppKit lifecycle, panels, hotkeys, shutdown
│   ├── Localizable.xcstrings
│   └── Tocaia.entitlements
│
├── TocaiaCore/                  domain and live service package
│   └── Sources/TocaiaCore/
│       ├── Models/              Sendable/Codable domain types
│       ├── Services/            protocols, stubs, live implementations
│       ├── Audio/               Core Audio, AVAudioEngine, PCM format
│       ├── STT/                 OpenAI Realtime transcription client
│       ├── LLM/                 prompts, chat client, meeting summarizer
│       ├── MCP/                 server configs, stdio and HTTP supervision
│       ├── Fixtures/            meeting scripts, WAV, TTS
│       ├── Scenarios/           scenario expectations and reports
│       ├── Meeting/             terminal meeting coordinator and events
│       ├── Matrix/              model comparisons and reports
│       ├── Persistence/         SwiftData records and config file store
│       └── Credentials/         credential wrappers backed by config file
│
├── TocaiaCore/Sources/tocaiactl/ debug CLI over core services
│
└── TocaiaUI/                    presentation layer
    └── Sources/TocaiaUI/
        ├── AppState.swift       @MainActor service composition root
        ├── MeetingRecorder.swift transcript, link and screenshot recording
        ├── Debug/               pipeline, logs, MCP, audio, agent tabs
        ├── Meetings/            active meeting and history
        ├── MenuBar/             popover and status entry
        ├── Settings/            AI, MCP, privacy, language, shortcuts
        ├── Suggestion/          card, NSPanel, controller
        └── Hotkeys/             global hide-all and Useful bindings
```

## Read order

| Topic | Doc |
| --- | --- |
| App lifecycle, scenes, menu bar, panels | `app-shell.md` |
| Domain models, service protocols, live/stub composition | `core.md` |
| Audio capture and OpenAI Realtime STT | `audio-stt.md` |
| LLM suggestions, summarization, target retrieval | `intelligence.md` |
| SwiftData meeting memory and future search | `memory.md` |
| MCP integrations | `mcp.md` |
| TCC, privacy, sharing, hide-all | `privacy-permissions.md` |

## Current data flow

```mermaid
flowchart LR
    userStart[StartMeeting] --> appState[AppState]
    appState --> audio[LiveAudioCaptureService]
    appState --> transcript[RealtimeTranscriptService]
    appState --> suggestions[LLMSuggestionService]
    appState --> meetings[SwiftDataMeetingStore]
    appState --> mcp[LiveMCPHostService]
    appState --> permissions[LivePermissionStore]
    audio --> sttClient[OpenAIRealtimeClients]
    sttClient --> transcript
    transcript --> recorder[MeetingRecorder]
    mcp --> suggestions
    suggestions -->|Meeting links| recorder
    recorder --> meetings
    transcript --> summary[MeetingSummarizer]
    summary --> meetings
    meetings -->|Manual retry| summary
    transcript --> suggestions
    suggestions --> panel[SuggestionPanelController]
    suggestions --> menu[MenuBarAndWindows]
    appState --> debug[DebugTelemetry]
    mcp --> debug
    permissions --> settings[SettingsAndPrivacyUI]
```

`AppState` is the composition root. The UI reads protocol-typed services from
`AppState`; live services are the default and stubs are opt-in with
`TOCAIA_USE_STUBS=1`.

Audio capture starts only in `AppState.startMeeting(...)`. The app can boot
MCP and refresh permissions at launch, but it does not open audio devices
until a meeting starts.

## Implemented vs. target

| Area | Implemented today | Still target or partial |
| --- | --- | --- |
| App shell | SwiftUI scenes, AppDelegate bridge, Dock app plus menu bar extra, NSPanel suggestion card, hide-all hotkey. | Move to `NSStatusItem` only if `MenuBarExtra` becomes limiting. |
| Audio | Microphone capture via `AVAudioEngine`; system audio via Core Audio process tap; 24 kHz mono S16LE frames. | ScreenCaptureKit fallback, wider device matrix, health watchdog beyond startup failures. |
| STT | Two OpenAI Realtime transcription sessions, one for mic and one for system audio. | Cost/byte telemetry and deeper reconnect diagnostics. |
| Suggestions | `LLMSuggestionService` debounces final transcript and calls OpenAI-compatible chat completions. | Deterministic entity extraction, retrieval scoring, suppression policy. |
| Meeting summary | Batch summaries, partial briefs and manual retry from Meeting Review. | Better provenance for decisions and action items. |
| Memory | SwiftData persists meetings, transcripts, decisions, action items, links, screenshot metadata and feedback. | Full-text search and retrieval indexes. |
| Debug | Live telemetry for audio, STT, LLM, MCP, logs, and pipeline state. | More per-call cost and latency detail. |
| MCP | Stdio and HTTP servers, explicit read-only meeting tools, bounded discovery and redacted diagnostics. | App Sandbox strategy and JSON-schema validation for tool arguments. |
| Permissions | Live microphone, system audio probe, screen-capture status/request, settings opener. | Polished onboarding and sharing-mode detection. |
| Config | Plain JSON config and credentials at `~/.tocaia/config.json`. | Optional migration UX and stronger user-facing security copy. |
