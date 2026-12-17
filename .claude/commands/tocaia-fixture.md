---
description: Generate a meeting-audio fixture from a natural-language briefing. Expands the briefing into MeetingScript (or Scenario) JSON, validates it, and runs `tocaiactl fixtures generate-audio` to produce a playable .wav.
argument-hint: <briefing text | path to briefing file> [--language pt-BR|en-US] [--provider stub|openai] [--scenario] [--output-dir DIR]
---

You are turning a natural-language meeting briefing into a reproducible
Tocaia audio fixture. Use the `tocaia-validation-harness` skill for the
schema invariants and the harness rules.

## Input

The user's briefing and flags are in `$ARGUMENTS`.

## Steps

1. **Parse arguments.**
   - If the first token is a path to an existing file, read the
     briefing from that file. Otherwise treat the leading non-flag
     text as the inline briefing.
   - Flags:
     - `--language pt-BR|en-US` — explicit language. Default `pt-BR`
       unless the briefing is clearly English (≥80% English tokens).
     - `--provider openai|stub` — TTS backend. Default `openai` (real
       speech, costs a few cents per fixture). Use `stub` only for
       debugging the generator itself — it emits sine-wave audio that
       will NOT transcribe via real STT, so the closed STT/LLM loop
       (`scenarios run` / `meeting run --audio-source file:…`) cannot
       use stub fixtures.
     - `--scenario` — generate a full `Scenario` (with expectations
       and stub triggers) instead of a bare `MeetingScript`.
     - `--output-dir DIR` — where to write the JSON + audio. Default
       `./fixtures/` for scripts, `./scenarios/` for scenarios.

2. **Check the briefing.** If it is shorter than ~10 words and does
   not name a topic, stop and ask the user one clarifying question
   (topic + number of speakers + language). Do not invent a topic from
   nothing.

3. **Re-read the schema** before generating. Always confirm field
   names against the current source:
   - `TocaiaCore/Sources/TocaiaCore/Fixtures/MeetingScript.swift`
   - If `--scenario`, also `TocaiaCore/Sources/TocaiaCore/Scenarios/Scenario.swift`

4. **Compose the script.**
   - `id`: kebab-case derived from the topic + language suffix, e.g.
     `cache-distribuido-pt-br`. Must be filesystem-safe.
   - `language`: BCP-47 tag (`pt-BR` or `en-US`).
   - `topic`: one sentence summarizing what the meeting is about.
   - `participants`: 3–5 entries. Each has `name`, `role`, and a
     `voice`. Map voices like this so audio stays varied even with the
     stub provider (which only uses `name`):
     - pt-BR-leaning roster: `nova`, `onyx`, `shimmer`, `alloy`.
     - en-US-leaning roster: `alloy`, `echo`, `fable`, `onyx`.
   - `turns`: 6–12 entries. Realistic technical dialogue in the target
     language — questions, decisions, follow-ups, numbers, concrete
     trade-offs. **No filler greetings** ("oi, tudo bem?", "hello,
     how are you?"). Every `speaker` must match a participant `name`
     exactly; `MeetingScript.validated()` rejects unknown speakers.
   - `pauseAfterSeconds`: optional, sparse — only where a beat makes
     the dialogue more natural. Keep most turns without it.
   - `targetDurationSeconds`: rough estimate based on turn count
     (~7s/turn for the stub).
   - `seed`: small integer; informational.

5. **If `--scenario`, add the assertion layer.**
   - `description`: one-line briefing summary.
   - `expected.transcriptContains`: 2–4 keywords or short phrases that
     literally appear in the generated turns. Lowercase the matching
     happens case-insensitively, so use natural casing in the
     `transcriptContains` entry.
   - `expected.suggestionsShouldInclude`: 1–3 phrases that
     `stubSuggestionTriggers` will plausibly emit.
   - `expected.minSuggestions`: usually `1`.
   - `stubSuggestionTriggers`: 2–4 entries. Each has `matches` (a list
     of lowercase substrings that appear in the transcript), `title`,
     `body`, and a `reason` like `trigger:<keyword>`. Anchor matches
     in actual turn text so the run goes green by default.

6. **Validate before writing.** Mentally check:
   - `id` non-empty, kebab-case.
   - `language` non-empty.
   - every `turn.speaker` ∈ `participants[*].name`.
   - JSON is well-formed and uses only fields from the schema.

7. **Write the JSON** to `<output-dir>/<id>.json`. Create the
   directory if missing. Use pretty-printed JSON with sorted keys.

8. **Generate audio.** Pick the matching CLI:

   For a script:
   ```sh
   ./bin/tocaiactl fixtures generate-audio \
     --script <output-dir>/<id>.json \
     --output <output-dir> \
     --provider openai
   ```

   `--provider openai` is the default and produces real speech (TTS
   credit cost: a few cents per fixture). Only pass `--provider stub`
   if the user explicitly asked for it — stub audio is sine tones and
   is useless for the `scenarios run` / `meeting run --audio-source
   file:…` closed loop.

   For a scenario, do not run `scenarios run` automatically (it would
   spend OpenAI Realtime + LLM credits). Instead, render the script
   side by writing an extracted MeetingScript to a sibling
   `<id>.script.json` and running `fixtures generate-audio` on that,
   or just point the user at `tocaiactl scenarios run` as a next
   step. Prefer the second option unless the user wants the audio
   right now.

   If `./bin/tocaiactl` is missing, fall back to
   `just ctl fixtures generate-audio …`.

9. **Report back** in this shape:
   - JSON path
   - `.wav` path
   - sidecar `.json` path
   - duration in seconds (read it from the sidecar's
     `durationSeconds` field)
   - suggested next step:
     - script: `afplay <wav>` (human listen) or
       `tocaiactl meeting run --audio-source file:<wav>` (closed-loop
       STT + LLM).
     - scenario: `tocaiactl scenarios run --scenario … --output …
       --fail-on-expectation` (E2E real, hits OpenAI Realtime + LLM).

## Rules

- **Never invent schema fields.** If a behavior cannot be expressed
  with the current `MeetingScript` / `Scenario` shape, say so and stop.
- **Default to `--provider openai`.** Real speech is the point of a
  fixture — if the closed STT/LLM loop ever consumes the `.wav`, stub
  sine tones will not transcribe. Use `--provider stub` only when the
  user explicitly asks for the offline/zero-cost path.
- **One language per fixture.** If the user mixes languages in the
  briefing, ask which one to target.
- **Speakers must round-trip.** A turn whose `speaker` is not in
  `participants` will fail decoding; verify before writing.
- **No credentials, no PII.** Do not put example API keys, real names,
  or private context into the script. Use generic technical roles.
- **Keep dialogue grounded.** If the briefing names tools, numbers,
  or decisions, fold them into specific turns. Avoid abstract
  philosophy.

## See also

- Skill: `tocaia-validation-harness` (full invariants, schema, CLI
  surface, validation commands).
- Source: `TocaiaCore/Sources/TocaiaCore/Fixtures/MeetingScript.swift`,
  `TocaiaCore/Sources/TocaiaCore/Scenarios/Scenario.swift`.
- Docs: `docs/development.md` § *Meeting-audio fixtures*, § *Scenario
  harness*.
- Reviewer for changes to the harness itself:
  `tocaia-harness-reviewer`.
