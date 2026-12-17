# Implementation plan

This page tracks delivered features and remaining validation goals.
Use the [architecture guide](architecture/README.md) for current service
behavior. The criteria below describe targets to verify.

## Current status summary

| Phase | Status | Notes |
| --- | --- | --- |
| MVP 0 - audio capture | Partial/done | Mic and system capture are live. Long-duration device/browser matrix and watchdog work remain open. |
| MVP 1 - streaming STT | Live | Two independent OpenAI Realtime transcription sessions. |
| MVP 2 - shell, permissions, debug | Partial/done | Dock app, menu bar, windows, hide-all, live permissions, debug telemetry are present. Polished onboarding remains open. |
| MVP 3 - retrieval through MCP | Partial | MCP host is live. Entity detection, retrieval policy, scoring, and persisted tool-call records remain open. |
| MVP 4 - passive cards | Partial | `NSPanel` suggestion card and hide-all exist. Suppression policy and sharing-mode detection remain open. |
| MVP 5 - meeting memory | Partial/done | SwiftData history and sidebar filtering are live. Full-text indexing remains open. |
| MVP 6 - screenshots/vision | Live | Opt-in main-display capture on trigger phrases, with local OCR and cooldown. |

## MVP 0 - simultaneous microphone and system audio capture

Goal: signed `.app` prototype with two real audio paths and visible meters.

Build:

- microphone capture through `AVAudioEngine`, with `AVCaptureSession` fallback;
- system audio through Core Audio process/default-output tap;
- per-channel RMS;
- recording of separate WAVs for mic and system;
- watchdog for anomalous tap silence.

Ready criteria:

- 30-60 minutes of capture without perceptible glitches;
- mic/system drift under 100 ms per hour;
- separate WAVs alignable by timestamp;
- RMS meter per channel;
- Meet, Zoom, and Teams tested in Chrome, Safari, and Edge;
- desktop Teams documented as pass/fail;
- watchdog detects zero-buffer or silent tap failure.

## MVP 1 - streaming STT with source separation

Goal: transcript stream with stable `me` vs. `others` attribution.

The live implementation uses independent microphone and system audio
sessions. Each session has its own queue and reconnect state.

Ready criteria:

- channel attribution correct for at least 95% of segments;
- interim transcript p50 under 700 ms after audible speech;
- final transcript p95 under 2.5 seconds;
- acceptable PT-BR/EN code-switching on real samples;
- WebSocket reconnection and bounded shutdown validated.

## MVP 2 - real shell, permissions, and debug

Goal: production-shaped macOS app shell.

Build:

- real menu bar shell, likely `NSStatusItem` if `MenuBarExtra` becomes limiting;
- Meeting Review window with active session and history
- debug panel;
- start/stop;
- TCC onboarding;
- active route and permission status;
- sanitized STT and pipeline telemetry
- hide-all shortcut.

Ready criteria:

- app runs as a Dock app with menu bar extra (`LSUIElement = NO`);
- TCC onboarding works on a fresh install;
- permissions persist across signed builds;
- debug explains why suggestions are shown or suppressed;
- hide-all works without network or agent dependencies.

## MVP 3 - entity-driven retrieval through read-only MCP

Goal: useful retrieval without autonomous agent behavior.

Build:

- regex and alias detection for PRs, Jira keys, repositories, codenames, URLs, and note titles;
- local Markdown lookup;
- GitHub lookup;
- Jira lookup;
- read-only MCP process supervision;
- timeouts, truncation, and debug records.

Ready criteria:

- top-1 retrieval correct in at least 80% of 50 real mentions;
- lookup p95 under 2 seconds warm cache, under 5 seconds with network;
- tool calls persisted with summarized input/output;
- failures visible in debug without breaking the meeting.

## MVP 4 - passive cards and suppression policy

Goal: safe, calm, non-focus-stealing suggestions.

Build:

- passive `NSPanel` card;
- bounded card stack with hover-aware countdowns
- score threshold;
- cooldown;
- dedupe;
- menu-bar fallback for risky sharing modes;
- sharing safety status.

Ready criteria:

- card does not steal focus;
- passive mode is click-through unless deliberately interactive;
- card auto-dismisses;
- hide-all dismisses immediately;
- sharing matrix tested for Meet tab, Meet window, Zoom window, entire screen, QuickTime, OBS, and second monitor;
- UI does not promise capture invisibility.

## MVP 5 - meeting memory

Goal: local searchable archive.

SwiftData persists meetings, transcript segments, decisions, action
items, links, screenshot metadata and accepted-suggestion feedback.
The Meeting Review sidebar filters metadata and summary briefs. Full-text
retrieval over transcripts and artifacts is a design goal.

Ready criteria:

- past meetings searchable;
- cited decision or link recoverable by FTS;
- correct top-3 in at least 80% of manual queries;
- migrations tested;
- embeddings criterion documented.

## MVP 6 - optional screenshots and selective vision

Enabled meetings use trigger phrases and a 90-second cooldown to
capture the main display. OCR runs locally. Further design goals
include meeting-window selection, cropping and perceptual deduplication.

Ready criteria:

- no capture when disabled;
- no continuous capture without trigger;
- low CPU while idle;
- dedupe removes near-identical frames;
- solves defined cases such as "look at this diff";
- measured cost and privacy impact.

## Mandatory spikes

1. Core Audio tap for 60 minutes across internal speakers, USB headphones, Bluetooth, and multi-output.
2. Browser/meeting matrix across Meet, Zoom, and Teams in Chrome, Safari, and Edge.
3. Microphone stack comparison: `AVAudioEngine` vs. `AVCaptureSession`.
4. OpenAI Realtime two-session STT for latency, attribution, reconnection, and cost.
5. TCC packaging with signed `.app`, ad-hoc vs. Apple Development signing, Finder/`open`/Xcode/Terminal launch.
6. Overlay capture matrix across tab share, window share, display share, QuickTime, OBS, and second monitor.
7. Read-only MCP with GitHub/Jira/Markdown, fixed schemas, timeout, and crash recovery.
8. Real FTS5 corpus with 100 notes/issues/PRs and 50 meeting mentions.

## Main risks

| Risk | Mitigation |
| --- | --- |
| Core Audio tap zero buffers or attenuation | RMS watchdog, calibration, tap rebuild, SCK fallback, BlackHole as plan C. |
| Chrome/Teams multiprocess audio | Dedicated browser/profile and global/default-output tap first. |
| Unstable TCC in development | `.app` bundle, stable Apple Development signing, launch through LaunchServices. |
| Microphone capture failures | Evaluate an `AVCaptureSession` fallback. |
| Overlay captured in screen share | Topological sharing strategy and panic hotkey; do not promise invisibility. |
| Cloud STT cost/privacy | Explicit onboarding, config-file tokens with restrictive permissions, redacted logs, later local mode. |
| Dangerous tool-calling | Read-only MCP, allowlist, fixed schemas, timeouts, truncation. |
| Weak lexical retrieval | Aliases first; embeddings only after measured miss rate. |
