# Usage

How to run and exercise the current Tocaia app.

## Requirements

- macOS Tahoe.
- Xcode 26+.
- Apple Silicon is the primary target.
- `just` for repository commands.

## Build

```sh
just build
```

This runs `xcodebuild` against `Tocaia.xcworkspace`, scheme `Tocaia`, Debug configuration, and writes derived data under `build/`.

## Run

```sh
just open
```

This builds and opens:

```text
build/Build/Products/Debug/Tocaia.app
```

You can also open `Tocaia.xcworkspace` in Xcode and run the `Tocaia` scheme.

## Clean

```sh
just clean
```

Removes the local build output and Swift package build folders.

## Package-only builds

```sh
just core    # swift build in TocaiaCore
just ui      # swift build in TocaiaUI
```

Use these while iterating on models, services, or SwiftUI code that does not require a full app build.

## Menu bar flow

1. Complete microphone and system audio onboarding. Use **Settings →
   Privacy** to check permissions.
2. In **Settings → AI Tools**, save an OpenAI transcription key.
   For optional suggestions and summaries, configure a chat provider,
   endpoint, model and key. Changing the chat endpoint origin requires a fresh
   key if one is already saved. Save before using **Test**. The
   transcription test waits for a Realtime session acknowledgment.
   The chat test sends a short prompt and checks for a text reply.
3. Open **Meeting review** from the menu bar. Enter a title and optional
   context, select the transcription language and start the meeting.
   The meters show actual capture. A warning flags an unavailable audio
   source or a storage problem.
4. Use **Pause** in Meeting Review or the popover to suspend audio capture,
   screenshot triggers and suggestion generation. If both sources fail
   on resume, the meeting stays paused and shows a warning. Check the
   audio devices and permissions, then choose **Resume** again.
5. Stop in **Meeting Review** to finish the transcript and request a
   summary. **Quit** finishes pending writes and skips or cancels
   summary requests, even if the provider is still responding.

Live start and resume require a saved OpenAI key. Removing it pauses
capture. Save a replacement and choose **Resume** to continue.
Changing chat models or credentials starts a fresh suggestion window.
The chat key at **Stop** determines whether Tocaia requests a summary.
Transcription-only meetings finish with their saved transcript and
links. With chat configured, the summary uses the full final transcript
and the selected chat endpoint.

A storage warning in Meeting Review and the menu bar indicates a
failed write or temporary storage. Check disk space and permissions.
Meetings held only in memory are lost on quit.

## Reviewing a meeting

If the app closes unexpectedly during capture, **Meeting Review**
marks the meeting as interrupted and shows an estimated duration. The
estimate runs through the latest saved speech segment or screenshot.
In transcription-only mode, the interruption notice appears beside
the meeting details.

![Interrupted capture in transcription-only mode](screenshots/capture-transcript-only-stub.png)

**Generate summary** appears when final speech and a chat key are
available. Choosing it sends the saved transcript and input context
to the configured chat provider.
The interruption notice stays visible after the summary completes.

![Recovered transcript after interrupted capture](screenshots/capture-recovery-stub.png)

**Summary incomplete** marks a pending summary in history. Open the
meeting and choose **Retry summary** to send the saved final transcript
and input context to the configured chat provider. If prompted, set up
the provider in **Settings → AI Tools** first. A partial brief stays
visible under **Summary** and **Context** while the summary is pending.
A retry requires at least one saved final speech segment. The completed
summary includes any decisions and action items the model identifies.

![Partial summary and retry in a simulated Portuguese meeting](screenshots/summary-retry-stub.png)

Use the Meeting Review sidebar to search titles, participants, input context
and summary briefs. **Links** collects URLs from transcripts and
successful automatic MCP lookups. MCP links omit query strings and
fragments. A card can have an optional link. Live model
suggestions are text cards.

## Screen capture

**Settings → Screen capture** controls optional screenshots. With
permission and the switch enabled, phrases such as “see my screen”
or “veja minha tela” in the final transcript can trigger a screenshot
of the main display and local OCR. A 90-second cooldown limits repeats.

## Windows

| Surface | How to open | Purpose |
| --- | --- | --- |
| Meeting Review | Popover or `Cmd-Shift-1` | Active meeting state, audio meters, transcript, history, decisions, action items, links, screenshots. |
| Debug panel | Popover or `Cmd-Shift-2` (only after enabling in Settings → General → Advanced) | Pipeline health, events, logs, audio levels, STT, agent, tools, network. |
| Settings | macOS Settings scene | User preferences and service configuration. |
| Onboarding | First launch only | Persistent permission flow (microphone, system audio). Re-shown if the user has not been through it. |

## Hide everything

Use the global shortcut:

```text
Control-Option-Command-H
```

Each press hides registered windows and clears visible and queued
cards. Capture continues. Fresh suggestions can appear immediately.
Reopen a window from the menu bar. Turn on **Stealth** there to
suppress incoming cards while sharing a screen.

## Marking a suggestion useful

Use the Useful button on a suggestion card, or the global shortcut:

```text
Control-Option-Command-Return
```

Change the shortcut in **Settings → Shortcuts → Mark suggestion useful**.
Each press marks the visible top card useful and dismisses it. Opening
a link is a separate action on the card. During an active meeting,
accepted suggestions contribute to a compact preference digest for
future live prompts.

## Running with stubs

Build and run the executable directly to pass environment variables to
a fresh process. The stub session uses in-memory configuration and
meeting data, simulated audio, transcription, suggestions, permissions,
telemetry, screenshot capture and MCP services. Global shortcut
registration, external authorization and changes to system permissions
are disabled in the demo.

```sh
just build
TOCAIA_USE_STUBS=1 TOCAIA_OPEN_WINDOWS=meetings \
  ./build/Build/Products/Debug/Tocaia.app/Contents/MacOS/Tocaia
```

The demo keeps completed meetings in memory until the app exits.

![Meeting review in Portuguese with simulated audio sources](screenshots/meeting-review-stub.png)

## Simulating a card

`TOCAIA_SIMULATE_CARD=1` emits the featured suggestion after launch.

```sh
TOCAIA_USE_STUBS=1 TOCAIA_SIMULATE_CARD=1 \
  ./build/Build/Products/Debug/Tocaia.app/Contents/MacOS/Tocaia
```

## Opening windows on launch

`TOCAIA_OPEN_WINDOWS` accepts comma-separated names, such as
`meetings,debug`.

Accepted window names match the SwiftUI scene ids in
`Tocaia/TocaiaApp.swift`:

| Name | Window |
| --- | --- |
| `meetings` | Meeting Review (now + history) |
| `debug` | Debug panel |
| `onboarding` | First-launch permission flow |

## Configuration

The live GUI and `tocaiactl` share `~/.tocaia/config.json`. Credentials
are plain JSON with restrictive file permissions. See the
[development guide](development.md#credential-resolution) for CLI
overrides and endpoint matching.

Useful variables:

| Variable | Effect |
| --- | --- |
| `TOCAIA_OPENAI_API_KEY` | OpenAI key (`tocaiactl` only; the GUI reads keys from `~/.tocaia/config.json`). |
| `TOCAIA_LLM_API_KEY` | Generic chat-completions key (`tocaiactl` only). |
| `TOCAIA_OPENROUTER_API_KEY` | OpenRouter provider key (`tocaiactl` only). |
| `TOCAIA_XAI_API_KEY` | xAI provider key (`tocaiactl` only). |
| `TOCAIA_MCP_NOTES_DIR` | Root for default filesystem/ripgrep MCP servers. |
| `TOCAIA_AUDIO_DEBUG=1` | Verbose Core Audio diagnostics. |
| `TOCAIA_MCP_PROBE=1` | GUI startup probe of configured notes servers. Use a dedicated notes root. |

## Expected mocks

The current visual reference is cataloged in [`design/mocks.md`](design/mocks.md). Mock files use descriptive file names.
