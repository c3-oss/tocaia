# Core

`TocaiaCore` is the domain and service boundary. It has no SwiftUI and no AppKit.

## Domain models

| Model | Purpose |
| --- | --- |
| `AudioLevel` | Point-in-time RMS level for an audio source. |
| `AudioSource` | Known capture source and device label. |
| `CaptureState` | User-visible capture state. |
| `DebugEvent` | Pipeline event shown in debug UI. |
| `Meeting` | Meeting list item with persisted summary status. |
| `MeetingDetail` | Full meeting view data. |
| `LinkMention` | URL and its source in the meeting. |
| `MeetingScreenshot` | Trigger, capture time, OCR text and image location. |
| `PermissionStatus` | TCC-like permission state. |
| `PipelineStageStatus` | Health of audio, STT, agent, tools, UI. |
| `Speaker` | `me` or named participant. |
| `Suggestion` | Card payload shown in popover/overlay. |
| `SuggestionFeedback` | Snapshot of a suggestion explicitly marked useful. |
| `SuggestionOrigin` | Source of a card, including live LLM output. |
| `SuggestionPreferenceDigest` | Bounded positive-feedback context for future suggestions. |
| `TranscriptSegment` | One transcript line. `hasFinalText` identifies finalized speech with non-whitespace content. |

All core models should stay `Sendable` where possible because real implementations will cross actor and task boundaries.

## Service protocols

Services expose protocols so the UI does not know whether it is talking to a
live implementation or a stub.

| Protocol | Live implementation | Stub implementation |
| --- | --- | --- |
| `AudioCaptureService` | `LiveAudioCaptureService` | `StubAudioCaptureService` |
| `TranscriptService` | `RealtimeTranscriptService` | `StubTranscriptService` |
| `SuggestionService` | `LLMSuggestionService` | `StubSuggestionService` |
| `SuggestionFeedbackStore` | `SwiftDataMeetingStore` | `StubSuggestionFeedbackStore` |
| `MeetingStore` | `SwiftDataMeetingStore` | `StubMeetingStore` |
| `DebugTelemetryStore` | `LiveDebugTelemetryStore` | `StubDebugTelemetryStore` |
| `PermissionStore` | `LivePermissionStore` | `StubPermissionStore` |
| `HideAllController` | `LiveHideAllController` | `StubHideAllController` |
| `MCPHostService` | `LiveMCPHostService` | `StubMCPHostService` |
| `ScreenshotCaptureService` | `LiveScreenshotCaptureService` | `StubScreenshotCaptureService` |

`HideAllController` is observable and main-actor isolated. Its live and
stub implementations notify a weak `HideAllObserver` synchronously
on each hide and when leaving Stealth. The menu reads `isStealth`
directly from the controller.

## AppState composition

`TocaiaUI.AppState` owns concrete service instances through protocol-typed properties. This gives the UI one stable dependency and lets implementations swap behind it.

The current initializer defaults to live services. Setting `TOCAIA_USE_STUBS=1`
constructs the stub stack for UI development, previews, screenshots, and work
that must avoid audio, network, persistence, or subprocesses.

Live stack:

```text
LiveAudioCaptureService
RealtimeTranscriptService
LLMSuggestionService
SwiftDataMeetingStore as MeetingStore and SuggestionFeedbackStore
LiveDebugTelemetryStore
LivePermissionStore
LiveHideAllController
LiveMCPHostService
LiveScreenshotCaptureService
```

`AppState.bootstrap()` starts non-audio background wiring: config observation,
MCP boot, optional MCP probe, and permission refresh observers. Audio capture
starts only in `AppState.startMeeting(...)`.

## Live behavior

`AppState` serializes meeting controls. `startMeeting` creates a
provisional record and starts audio. It rolls back the record if
startup fails or stop interrupts startup. With capture available,
`MeetingRecorder` subscribes to the transcript before
`TranscriptService.start(meetingID:language:)` runs. The GUI calls
`SuggestionService.start(initialContext:onMeetingLinks:)` with a
callback scoped to that recorder.

- **Pause** suspends the recorder’s screenshot triggers, flushes
  pending transcript changes, suspends STT and suggestions, releases
  audio devices and hides cards.
- **Resume** restarts audio first. If both sources fail, the meeting
  stays paused and `resumeFailed` shows a warning until capture resumes
  or the meeting ends. A single healthy source supports degraded capture.
- **Credential rotation** uses `TranscriptService.disconnect()` to
  keep subscribers and the meeting backlog. A paused session reconnects
  on resume. Removing the OpenAI key pauses a live session and
  invalidates pending controls. Restoring the key allows explicit resume.
- **Stop** records whether a chat key is configured, ends capture and
  suggestions, calls `MeetingStore.markCaptureEnded(meetingID:at:summaryPending:)`,
  stops transcription and drains the recorder. With chat configured,
  `MeetingSummarizer` reads the final backlog.
  `retrySummary(for:)` allows one manual retry at a time, using the
  saved final transcript and input context.
- **Quit** drains transcription and queued writes. It skips new
  summaries and cancels outstanding requests. Shutdown proceeds even
  if the provider is still responding. Meetings with chat and final speech
  retain their pending flag until the summary completes.

`storageDegraded` tracks temporary storage and failed writes by type.
A successful write of the same type clears that failure once any
missing final segments are saved. Starting a new meeting resets
transient failures. Volatile storage keeps the warning
active for the session. `captureDegraded` reflects audio source errors.
See [memory](memory.md) and [audio and STT](audio-stt.md) for details.

## Stub behavior

`TOCAIA_USE_STUBS=1` selects in-memory config, meetings and feedback,
mock permissions and telemetry, synthetic audio and transcript streams,
simulated cards, a stub screenshot service and a stub MCP host. The
demo runs without provider credentials.

## Persistence and config boundary

Meeting data is stored by SwiftData records under
`TocaiaCore/Sources/TocaiaCore/Persistence/`. User-controlled config and API
keys live in `~/.tocaia/config.json`, owned by `ConfigFileStore`.

The GUI and `tocaiactl` share this file. During reload the store
retains the last valid snapshot if reading or decoding fails. Removing
the file restores defaults. Writes synchronize the temporary file
before renaming it into place. Tests use isolated stores.

## Extension guidance

When a real subsystem needs more data:

1. prefer extending the domain model with additive optional fields;
2. avoid leaking provider JSON into UI models;
3. keep provider-specific DTOs inside the subsystem;
4. update this doc and the relevant architecture page;
5. keep visible UI strings in `TocaiaUI` or localization resources, not in service internals.
