# Concepts

Shared vocabulary for Tocaia.

## Product idea

Tocaia is a silent technical secretary for meetings. It lives in the macOS menu bar, listens to the meeting, understands the conversation, and surfaces a useful link, issue, note, or past decision at the right moment.

The design standard is calm usefulness. The app should be peripheral by default and central only when the user asks for it.

## Meeting

A meeting is one capture session. `Meeting` and `MeetingDetail`
represent its metadata, transcript, summary, decisions, action items,
links and optional screenshots. `SwiftDataMeetingStore` provides local
persistence. Stub mode uses `StubMeetingStore` in memory.

## Capture state

`CaptureState` is the user-visible state of the assistant:

| State | Meaning |
| --- | --- |
| `idle` | Tocaia is ready but not listening. |
| `listening` | Microphone/system capture is active. |
| `processing` | Audio or transcript is being analyzed. |
| `suggestionAvailable` | A new suggestion is available. |
| `paused` | Capture is explicitly paused. |

The menu bar icon must make listening vs. not listening obvious at a glance.

## Audio sources

The product separates two sources:

- microphone: the user's voice, shown as `Speaker.me` / `You`;
- system audio: meeting downlink and other participants.

The current live implementation uses microphone capture plus Core Audio
process taps for system audio. Stub mode simulates RMS levels.

## Transcript segment

A transcript segment is a finalized or interim span of speech. Today it is modeled as `TranscriptSegment` with:

- timestamp;
- speaker (`me` or named participant);
- text;
- `isFinal`.

The current STT implementation streams mic and system audio through separate
OpenAI Realtime transcription sessions. Future model work may add richer word
timing, confidence, and source metadata.

## Suggestion

A suggestion is a contextual card surfaced during the meeting. It has:

- origin such as GitHub, GitLab, Jira, Markdown, past meeting, or document;
- title;
- body;
- optional badge;
- optional primary URL;
- timestamp;
- reason.

Live model cards present text. Cards with a `primaryURL` also offer a
link. `SuggestionStackModel` manages the visible stack at the chosen
corner. Defaults are four cards and a 15-second timeout. Hover pauses
the countdown. The newest card displaces the oldest at capacity.

**Useful** records local positive feedback. A compact digest guides
future suggestions. The digest combines repeated URLs by origin.
Deleting a meeting removes its contribution to that digest.

## Entity

An entity is a thing detected in conversation that can drive retrieval:

- PR number;
- Jira key;
- repository name;
- project alias;
- markdown note title;
- person;
- URL;
- past decision.

The target pipeline is deterministic first: regexes, aliases, and explicit lookup before any LLM synthesis.

## Meeting memory

SwiftData stores past sessions and accepted-suggestion feedback.
The Meeting Review sidebar filters titles, participants, input context and
summary briefs. Full-text indexing is a separate retrieval goal.

## Debug telemetry

The opt-in Debug panel shows source health, STT events, suggestion
activity, tool calls and errors. Diagnostics use status, timing and
counts to limit exposure of meeting content.

## Hide everything

`Control-Option-Command-H` hides registered windows and dismisses cards.
The action is local and leaves capture running. Use the menu bar to
reopen windows or turn on Stealth to suppress incoming cards.

## Sharing topology

Assume that a shared display includes any visible cards. Share a
specific window or tab when possible and use Stealth when presenting.

## V1 boundary

Current product boundary:

- regular Dock app with persistent menu bar extra;
- Meeting Review window for active sessions and history
- floating suggestion card;
- debug panel;
- permission onboarding;
- settings;
- meeting review backed by SwiftData meeting persistence;
- live audio/STT/LLM pipeline that starts only with an explicit meeting.

Out of scope for V1:

- continuous vision;
- heavy local STT;
- write-capable integrations;
- autonomous agent behavior;
- organization or multi-user features;
- guarantees that overlays are excluded from full-screen capture.
