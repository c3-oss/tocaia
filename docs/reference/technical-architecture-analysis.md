# Technical architecture analysis

This is the English translation and normalization of the technical architecture response source document.

## Direct verdict

The proposed product is feasible with native Swift, Core Audio taps as the primary system-audio path, ScreenCaptureKit as fallback, cloud STT separated from the agent, MCP for integrations, SQLite/FTS5 for memory, and topological overlay privacy.

Recommended refinements:

- use Deepgram multichannel as the primary STT path, not two independent sessions;
- treat `AVCaptureSession` as a real microphone fallback, not only `AVAudioEngine`;
- be conservative with screen capture permission assumptions because TCC/ScreenCaptureKit flows matter more than a single universal usage string;
- prove audio and STT before investing in agent behavior and overlay polish.

## Native Swift stack

Native Swift is the correct choice. The hard parts are TCC, Core Audio, ScreenCaptureKit, AppKit overlays, signing, and app lifecycle. Electron or Tauri would still need native bridges for those parts.

Use SwiftUI for normal views and AppKit for shell behavior: menu bar, windows, `NSPanel`, hotkeys, permissions, and lifecycle.

## Audio capture

Primary direction:

- microphone through `AVAudioEngine`, with `AVCaptureSession` fallback;
- system audio through Core Audio process/default-output tap;
- global/default-output tap excluding Tocaia for MVP reliability;
- browser/profile discipline for meetings;
- per-process helper selection later.

Implementation should isolate Core Audio tap creation, aggregate device setup, IOProc, and teardown in a small module. Add RMS watchdog and controlled tap rebuild for zero-buffer/silence failures.

## STT

Use Deepgram Nova-3 for passive meeting listening. Use one multichannel session first:

```text
channel 0 = microphone / me
channel 1 = internal audio / others
encoding = linear16
sample_rate = 48000 or 16000, test
channels = 2
multichannel = true
interim_results = true
model = nova-3
```

Two sessions are an experimental fallback because they create alignment, drift, ordering, reconnection, and merge complexity.

## Agent and tools

Use deterministic pipeline first:

1. transcript;
2. regex/alias entity detection;
3. directed retrieval;
4. scoring/suppression;
5. LLM only for synthesis or ambiguity resolution;
6. MCP tool-calling with read-only allowlist.

Do not begin with a free-form autonomous agent.

## Swift concurrency

`AsyncStream`, `Task`, actors, and structured cancellation are sufficient for the single-user cloud-STT architecture.

Do not perform heavy work on the audio callback or UI thread. Isolate local STT, diarization, continuous OCR, embeddings, or multimodal workloads if they become real.

## SQLite and search

Use SQLite with GRDB and FTS5 first. Add aliases before embeddings. Consider embeddings only after measured miss rate shows FTS/aliases are insufficient.

## Overlay privacy

Use `NSPanel` for passive cards, but do not rely on window sharing flags for privacy. Full-screen/display capture may capture visible overlays. Use topology: tab/window share, second monitor, menu-bar fallback, and hide-all.

Recommended panel traits:

```swift
panel.styleMask = [.borderless, .nonactivatingPanel]
panel.isFloatingPanel = true
panel.hidesOnDeactivate = false
panel.level = .floating
panel.collectionBehavior = [
    .canJoinAllSpaces,
    .fullScreenAuxiliary,
    .transient,
    .ignoresCycle
]
panel.backgroundColor = .clear
panel.isOpaque = false
panel.hasShadow = true
panel.ignoresMouseEvents = true
```

## Target modules

- AppShell: coordinator, status item, windows, hotkeys.
- Permissions: onboarding and TCC wrappers.
- AudioCaptureKit: mic source, tap source, fallback, interleaver, health monitor.
- STT: Deepgram client, session manager, normalizer.
- Meeting Core: meeting session, context actor, timeline, telemetry.
- Intelligence: entity extraction, retrieval, tool router, policy, synthesis.
- Presentation: overlay coordinator, panel, card view, menu bar status.
- Memory: repositories and FTS indexer.
- MCP: process supervisor and read-only clients.
- Optional vision: screen worker, crop/dedupe/OCR.

## Execution flow

1. App launches as signed `.app`.
2. App shell creates menu bar and onboarding/control surfaces.
3. Onboarding checks microphone and system audio permissions.
4. User starts a meeting.
5. Meeting session creates context and persistence record.
6. Audio manager starts mic and system audio.
7. Interleaver creates 2-channel PCM.
8. Deepgram client streams audio and receives transcript.
9. Transcript is normalized and broadcast.
10. Memory persists final segments.
11. Entity worker detects references.
12. Retrieval queries SQLite and MCP.
13. Policy scores and dedupes.
14. Overlay coordinator shows or suppresses card.
15. Debug displays route, latency, tool calls, and policy reasons.
16. Stop cancels workers, finalizes STT, closes taps, and writes summary.

## Permission matrix

See [`../architecture/privacy-permissions.md`](../architecture/privacy-permissions.md) for the operational version. The important point is to test TCC with a signed app bundle and launch through LaunchServices.

## Phased MVP plan

See [`../implementation-plan.md`](../implementation-plan.md). The key sequencing is:

1. capture;
2. STT/source separation;
3. shell/permissions/debug;
4. retrieval/MCP;
5. cards/policy;
6. memory;
7. optional vision.

## Final architecture summary

Proceed with:

```text
Swift/AppKit shell
+ global/default-output Core Audio tap
+ separate microphone capture
+ Deepgram Nova-3 multichannel
+ MeetingContext actor
+ deterministic workers
+ read-only MCP
+ SQLite/FTS5
+ topological overlay privacy
```

The first real milestones must prove stable capture, low drift, separated source attribution, and reliable multichannel STT.
