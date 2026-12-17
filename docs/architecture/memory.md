# Memory

Meeting memory is the local archive of what Tocaia heard, summarized, and
surfaced.

## Storage and recovery

`PersistenceContainer` opens
`~/Library/Application Support/Tocaia/store.sqlite`. If opening fails,
a read-only SQLite `PRAGMA quick_check(1)` probes for corruption.
Confirmed corruption triggers quarantine under
`store.sqlite.broken-<UUID>` with associated `-wal`, `-shm` and
`-journal` files before rebuilding. A failed move triggers an attempt
to restore the moved files.

Other open failures preserve the disk store. If disk storage remains
unavailable, `PersistenceContainer.isVolatile` signals temporary
in-memory storage. `AppState.storageDegraded` warns users about
temporary storage and failed meeting writes.

## Current store

SwiftData records live under `TocaiaCore/Sources/TocaiaCore/Persistence/`.

| Record | Purpose |
| --- | --- |
| `MeetingRecord` | Title, start/end, input context, summary brief, `summaryPending`, capture owner PID and `captureInterrupted`. |
| `TranscriptSegmentRecord` | Transcript text, timestamp, speaker, final/interim state. |
| `DecisionRecord` | Decision extracted at meeting stop. |
| `ActionItemRecord` | Action item extracted at meeting stop, including done state. |
| `LinkMentionRecord` | URL and source from transcript or successful MCP tool result. |
| `ScreenshotRecord` | PNG path, trigger phrase and OCR text. |
| `SuggestionFeedbackRecord` | Accepted card, meeting ID, origin and acceptance count. |

`SwiftDataMeetingStore` is an actor and is the only persistence interface UI
code should use. Views call through `AppState`, not SwiftData directly.

## Write lifecycle

1. `MeetingStore.startMeeting` creates a provisional record. The app
   removes it on failed capture startup. Active records stay out of
   history until capture ends.
2. `MeetingRecorder` queues writes in order. It coalesces partial
   segments by ID for one second and queues finals immediately.
   Final segments take precedence over late partials. A failed final
   keeps its ID for one retry after a successful transcript write and
   one last attempt at stop. Link extraction uses final text and
   successful MCP tool results.
3. `markCaptureEnded(meetingID:at:summaryPending:)` writes the capture
   end and summary intent together. Transcription-only sessions finish
   with the flag clear. The two-argument overload requests a summary.
4. `savePartialSummary` saves a nonempty brief and keeps the summary
   pending. A failed retry preserves any existing brief. `finalize`
   writes the completed brief, decisions and action items once and
   clears the flag. Both paths preserve the capture end time.
5. `SuggestionFeedbackStore` consolidates accepted cards within each
   meeting and origin. The key is the exact URL when present or a
   title normalized for case and whitespace. The app keeps up to
   200 active records, ranked by accept count and recency.

An open capture belongs to its creating store. A process-local set of
meeting IDs identifies active stores in the same process. Across app
instances the store checks the PID, effective user ID and process
start time. When macOS restricts full process information, the short
BSD record identifies the user. A PID reused by another user leaves
the meeting accessible. A live owner keeps the meeting out of history.

For an open record whose owner is gone, history and detail report
`captureInterrupted` and estimate the end from the latest stored segment
or screenshot, using the start time as a lower bound. Reading history
leaves the record intact. A nonempty final segment makes the transcript
eligible for optional summary generation (`Meeting.summaryRecovery`
is `.generate`). An incomplete request sets `.retry`, even when the
provider returns an empty brief. Both states expose `summaryPending`.
Saving a partial or complete summary persists the estimated end and
the interruption flag.

The preference digest combines repeated URLs from the same origin
across meetings at read time. Stored records retain their owners.
Deleting a meeting removes its feedback and its contribution to future
digests. Cards with equal titles and no URL stay separate across
meetings. The digest excludes legacy records with no meeting ID and
multiple acceptances. Feedback consolidation and meeting deletion
remove these records.

The store verifies ownership, reports missing records and rolls back
failed saves. It commits deletion of the meeting and related records
before removing the screenshot directory.

## Search target

The Meeting Review sidebar filters titles, participants, input context and
summary briefs. Full-text search and local retrieval indexes remain
design goals. Prefer inspectable lexical search and aliases first for
technical terms, exact references and project names.

## Embeddings criterion

Add embeddings only after measurement.

Concrete criterion: on a real corpus of at least 100 notes/issues/PRs and 50
real meeting mentions, if alias-enhanced lexical search fails to put the
correct item in the top 3 more than 15-20% of the time, vectors start to
justify their cost.

Before that point, embeddings add:

- model choice;
- indexing lifecycle;
- storage growth;
- explainability issues;
- harder debugging;
- possible privacy concerns.

## Meeting review

The Meeting Review window reads details through `MeetingStore`. It offers
summary, decisions, action items, transcript, links, screenshots and
context. Users can rename or delete a saved meeting and mark action
items complete.
