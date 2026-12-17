# Tocaia Fixture From Briefing Prompt

Use this prompt when turning a natural-language meeting briefing into a
reproducible Tocaia audio fixture (or full scenario). The Claude Code
mirror lives at `.claude/commands/tocaia-fixture.md` (`/tocaia-fixture`).

Always pair this with `.codex/skills/tocaia-validation-harness/SKILL.md`
for the schema invariants and harness rules.

## Inputs to resolve

- **Briefing**: free-form description of the meeting. May be inline
  text or a file path.
- **Language**: `pt-BR` (default) or `en-US`. Default to `pt-BR`
  unless the briefing is clearly English (≥80% English tokens).
- **Provider**: `stub` (default, network-free) or `openai`. Use
  `openai` only when the operator explicitly opts in.
- **Mode**: `MeetingScript` (default) or `Scenario` (when
  expectations and stub triggers are wanted).
- **Output directory**: `./fixtures/` for scripts, `./scenarios/`
  for scenarios.

## Steps

1. Read the briefing. If it is shorter than ~10 words and does not
   name a topic, ask one clarifying question (topic, number of
   speakers, language) before generating anything.
2. Re-read the schema before composing JSON:
   - `TocaiaCore/Sources/TocaiaCore/Fixtures/MeetingScript.swift`
   - For scenarios, also
     `TocaiaCore/Sources/TocaiaCore/Scenarios/Scenario.swift`.
3. Compose the meeting script:
   - `id`: kebab-case from topic + language suffix; filesystem-safe.
   - `language`: BCP-47 (`pt-BR` or `en-US`).
   - `topic`: one sentence.
   - `participants`: 3–5 entries with `name`, `role`, and `voice`
     (pt-BR-leaning: `nova`/`onyx`/`shimmer`/`alloy`; en-US-leaning:
     `alloy`/`echo`/`fable`/`onyx`).
   - `turns`: 6–12 grounded technical exchanges. No filler greetings.
     Every `speaker` must match a participant `name`.
   - `pauseAfterSeconds`: optional, sparse.
   - `targetDurationSeconds`: rough estimate (~7s/turn for stub).
   - `seed`: small integer.
4. If generating a `Scenario`, add:
   - `description`: one-line briefing summary.
   - `expected.transcriptContains`: 2–4 substrings present in the
     turn text (case-insensitive match).
   - `expected.suggestionsShouldInclude`: 1–3 phrases that the
     triggers below will emit.
   - `expected.minSuggestions`: usually `1`.
   - `stubSuggestionTriggers`: 2–4 entries. `matches` lowercase
     substrings anchored in actual turns; `title`, `body`, and
     `reason: trigger:<keyword>`.
5. Validate the JSON mentally:
   - `id`, `language` non-empty.
   - every `turn.speaker` in `participants[*].name`.
   - only schema fields, pretty-printed with sorted keys.
6. Write the JSON to `<output-dir>/<id>.json`. Create the directory
   if missing.
7. Generate audio:

   ```bash
   ./bin/tocaiactl fixtures generate-audio \
     --script <output-dir>/<id>.json \
     --output <output-dir> \
     --provider <stub|openai>
   ```

   Fall back to `just ctl fixtures generate-audio …` when the release
   binary is missing.

   For scenarios, do not run `scenarios run` automatically — it
   evaluates. Either render the embedded script side by side and run
   fixtures on it, or point the operator at
   `tocaiactl scenarios run --scenario … --output … --tts-provider
   stub --fail-on-expectation` as a next step.
8. Report:
   - JSON path.
   - `.wav` path.
   - Sidecar `.json` path.
   - Duration (from the sidecar's `durationSeconds`).
   - Suggested next step.

## Rules

- Never invent schema fields. If a desired behavior cannot be
  expressed with the current `MeetingScript` / `Scenario` shape, say
  so and stop.
- Default to `--provider stub`. Do not silently call OpenAI.
- One language per fixture. Ask before mixing.
- A turn whose `speaker` is not in `participants` will fail decoding;
  verify before writing.
- No credentials, no PII, no real names from the operator's context.
- Ground the dialogue in the briefing (tools, numbers, decisions).
  Avoid abstract philosophy.

## See also

- `.codex/skills/tocaia-validation-harness/SKILL.md` — invariants,
  full CLI surface, validation commands.
- `TocaiaCore/Sources/TocaiaCore/Fixtures/MeetingScript.swift`
- `TocaiaCore/Sources/TocaiaCore/Scenarios/Scenario.swift`
- `docs/development.md` § *Meeting-audio fixtures*, § *Scenario
  harness*.
- Reviewer for harness changes: `tocaia-harness-reviewer`.
