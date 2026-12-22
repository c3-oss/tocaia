---
name: tocaia-audio-stt
description: Audio capture and realtime transcription rules for Tocaia. Use when changing LiveAudioCaptureService, Core Audio code, RealtimeTranscriptService, OpenAI realtime STT, pause behavior, or audio telemetry.
---

# Tocaia Audio and STT

Use this skill before changing capture, audio routing, realtime STT, pause
semantics, or telemetry.

The invariants below operationalize `INTENT.md` § *Principles*
(audio-only-when-asked, pause-is-real, transparent capture) and § *In
scope (current)* (mic + system audio at 24 kHz mono S16LE through OpenAI
Realtime). Anything that pushes toward continuous capture, heavy local
STT, or vision belongs in a § *Out of scope* conversation first.

## Current live path

Audio starts only from `AppState.startMeeting(...)`. It must never start at
app launch.

```text
LiveAudioCaptureService
  -> microphone frames from AVAudioEngine
  -> system frames from Core Audio process tap
  -> 24 kHz mono signed 16-bit linear PCM
  -> RealtimeTranscriptService
  -> OpenAIRealtimeTranscriptionClient "mic"
  -> OpenAIRealtimeTranscriptionClient "system"
  -> TranscriptSegment stream
```

Each OpenAI Realtime session has its own source label. Transcript identity is
keyed by `<sourceLabel>#<itemID>` so mic and system upstream item IDs cannot
collide.

## Pause and stop invariants

`togglePause()` is real capture suspension:

- `audio.pause()`
- `transcript.suspend()`
- `suggestions.suspend()`

While paused, no new audio frames should reach OpenAI.

`stopMeeting()` stops suggestions, cancels segment persistence, stops
transcription, summarizes final transcript when possible, finalizes SwiftData
meeting state, then stops audio so the mic indicator goes dark.

## Core Audio rules

Realtime callbacks must not:

- call actors;
- perform network work;
- write SwiftData;
- log heavily;
- allocate large objects;
- block on async work.

Use ring buffers, serial escape hatches, and `AsyncStream` boundaries outside
the callback path.

## Telemetry and degraded modes

Record startup errors when one source fails. If both sources fail, abort the
meeting start so the UI does not claim it is listening while recording
nothing.

If system audio is degraded but microphone capture works, the meeting may
continue with a visible degraded status. Do not silently report both sources
as healthy.

## Testing and validation

Focused validation:

```bash
cd TocaiaCore && swift test
just core
```

Manual validation for capture work:

- start a meeting only after permissions are granted;
- confirm macOS mic indicator is off before start and after stop;
- pause and verify no new transcript frames appear;
- exercise mic-only failure and system-audio failure paths;
- inspect Debug panel audio/STT telemetry.

## See also

- `INTENT.md` § *Principles* (audio-only-when-asked, pause-is-real) and § *In scope (current)*.
- `docs/architecture/audio-stt.md`
- `TocaiaCore/Sources/TocaiaCore/Services/LiveAudioCaptureService.swift`
- `TocaiaCore/Sources/TocaiaCore/Services/RealtimeTranscriptService.swift`
- `TocaiaCore/Sources/TocaiaCore/STT/`
