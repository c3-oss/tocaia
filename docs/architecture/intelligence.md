# Intelligence pipeline

## Live suggestions

`LLMSuggestionService` subscribes to transcript events when the meeting
starts. It uses an OpenAI-compatible Chat Completions endpoint. The
window includes only final segments received with a matching chat key.
Changing the key, provider, model or endpoint resets that window.
The separate summary path uses the complete final transcript.

1. Keep the latest 40 final segments. A request becomes due after
   eight seconds of quiet or 200 pending words by default. Questions
   cap the wait at 1.5 seconds. The detector recognizes `?` or `？`
   before closing quotes, brackets or punctuation, and common English
   and Portuguese openings such as “how do” and “qual foi” in the last
   clause, including questions transcribed with a final period. Each
   new final resets the timer. Due work during a request
   merges into one follow-up.
2. Read the current model configuration and matching credential.
   Include meeting input context and a compact digest of up to eight
   accepted suggestions. Repeated accepts carry a reinforcement count.
3. When an MCP host is present, offer only
   [eligible meeting tools](mcp.md#meeting-tools). The default loop
   permits five model iterations and limits each tool result to 4,000
   characters plus a truncation notice.
4. Decode a compact text suggestion or skip. Publish a suggestion to
   subscribers through `SuggestionService.stream()`. Cards carry no
   inferred primary URL. The recorder extracts link mentions from final
   transcript text and successful MCP results.

Pause cancels queued and active work. Invalidated requests cannot
publish a card or start subsequent tools. Resume waits for fresh final
segments. Stop clears suggestion history. Stealth controls presentation
independently of the model pipeline.

## Diagnostics

Telemetry includes request timing, token usage when available, tool
identifiers, outcomes and `flush_deferred`. Provider failures map to
sanitized categories and HTTP status. Keep provider text, model skip
reasons and tool arguments out of diagnostics.

## Meeting summary

With a chat key configured at stop, `MeetingSummarizer` processes all
nonempty final segments after transcription drains. Each request
includes bounded input context and at most
24,000 UTF-8 bytes of rendered transcript, with a completion budget of
1,500 tokens. The summarizer joins distinct briefs and deduplicates
decisions by text and action items by text, assignee and due date.

The summarizer continues with the next batch after a failed request
or invalid response. A change of chat key or model configuration stops
further requests in the batch sequence. A batch with empty decision
and action lists and an explicit `contextBrief` of `""` or `null`
counts as a valid empty result. `Summary.isComplete` requires a valid result
from every batch. The app saves a partial brief when available and
keeps the summary pending for [manual retry](../usage.md#reviewing-a-meeting).
A complete summary adds decisions and action items through
`MeetingStore.finalize`. Empty transcripts finalize locally.

## Retrieval design goals

The following sections describe a deterministic retrieval and scoring
policy under consideration. The live path uses model-directed calls to
explicitly allowed read-only tools.

## Entity detection

Start with explicit detectors:

| Entity | Example |
| --- | --- |
| Jira issue | `BUG-1234`, `ABC-42` |
| GitHub PR | `PR 482`, `pull request 482` |
| Repository | `c3-oss/tocaia`, `tocaia` alias |
| Markdown note | title or known alias |
| Past meeting | recurring meeting name |
| URL | direct link mention |
| Person | named participant or owner |
| Project alias | internal codename |

Do not start with an autonomous agent reading all context freely.

## Retrieval

Retrieval sources:

- local meeting memory and future full-text search index;
- markdown notes through MCP;
- GitHub through MCP;
- Jira through MCP;
- filesystem context through MCP, read-only.

Every lookup needs:

- timeout;
- bounded result count;
- truncation;
- source label;
- debug record;
- failure that does not break the meeting.

## Scoring and suppression

`SuggestionPolicyEngine` should consider:

- best retrieval score;
- entity confidence;
- recency in transcript;
- whether the card was already shown;
- cooldown by entity key;
- sharing mode;
- current capture state;
- user suppression for this meeting.

Default product policy: better not to show a card than to show an irrelevant one.

## LLM role in the retrieval design

Use the model to resolve a small set of plausible resources, compress a
retrieved item or explain why a past decision matters. Keep the transcript
and retrieval results as the factual basis for each suggestion.
