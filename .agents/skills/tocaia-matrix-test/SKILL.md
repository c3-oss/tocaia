---
name: tocaia-matrix-test
description: Run model × scenario matrix tests against existing Tocaia fixtures, parse JSONL events, and render comparative tables and bar charts. Use when the user asks to compare LLM models, benchmark a new model, or re-run a saved matrix across scenarios.
---

# Tocaia Matrix Test Runner

Use this skill for explicit requests to compare models or rerun a
saved matrix. Read `tocaia-validation-harness` and `docs/development.md`
for fixture format, provider configuration and credential resolution.

## Scope and costs

A matrix launches one real `meeting run` per model and scenario. Each
cell uses OpenAI Realtime speech recognition and can send transcript
text, context and MCP tool results to the chat provider. Use approved
fixtures and trusted endpoints. Keep runs local and out of CI.
For offline checks, use `just test-filter Matrix` and inspect saved
reports.

## Prepare inputs

1. Identify the requested models, scenarios and overrides. Inspect
   `matrices/` and reuse a matching template. For a new template,
   start with `just ctl matrix sample-config`.
2. Verify a spoken `<scenario-id>.wav` in the chosen fixtures directory
   for each scenario. For requested speech generation, follow
   `.agents/prompts/tocaia-fixture-from-brief.md` with explicit approval
   for live TTS. Keep scripts separate from
   `<script-id>.metadata.json`. The runner reads the WAV and optional
   expectations sidecar.
3. Inspect `<scenario-id>.expectations.json`. Use `mustMatch` and
   `mustNotMatch` regex lists, `minToolCalls` and `maxToolCalls`,
   `requireSuggestion` and `allowSkip`. Unknown keys, malformed regexes
   and inconsistent counts fail preflight. Without a sidecar a
   suggestion is `ungraded`.
4. Confirm each `providerID`, `baseURL` and `apiKeyEnv`. Use the name
   of the provider variable, never its contents. For custom origins,
   pair `TOCAIA_CUSTOM_<NAME>_API_KEY` with the matching
   `TOCAIA_CUSTOM_<NAME>_BASE_URL`. Use `--config-file` to select a
   separate settings snapshot. Verify the MCP roots and tools it
   enables. Keep credentials out of reports and chat.
5. Use `shared.inputContext` for a glossary of proper names or STT
   variants. For inline runs use `--models` and `--scenarios` with
   comma-separated IDs, `TOCAIA_MATRIX_INPUT_CONTEXT` and
   `TOCAIA_MATRIX_LANGUAGE`. Prefix each model with its provider.
   Keep a routed model’s full ID after `openrouter/`.

## Run a requested comparison

`just ctl` runs from `TocaiaCore/`. This example assumes spoken WAVs
in the repository’s `fixtures/` directory for all selected scenarios.

```sh
just ctl matrix list-templates --dir ../matrices
out=$(mktemp -d)
just ctl matrix run --config ../matrices/tuned-grok-vs-gpt.json \
  --fixtures-dir ../fixtures --output-dir "$out" --fail-on-miss
```

Global overrides include `--temperature`, `--max-tokens` and
`--reasoning-effort`. Keep the effective settings in the report
summary. `--report-format` accepts `json`, `text` or `both`. The
default writes `report.json` and `report.txt`. `--no-color` disables
terminal color.

The runner processes cells serially and passes provider settings
directly to each child. The saved configuration stays intact. Each
cell has distinct JSONL and stderr files. A failed or timed-out child
produces `error`. File playback requires a nonempty final transcript
and ordered `listening`, `audio_eof` and `stopped` events.

## Read and present results

Read `report.json` even after a nonzero exit when a report exists.
`--fail-on-miss` includes `miss`, `hallucination`, `parse_fail` and
`error`. A missing required suggestion is a miss. Preserve `skip`,
`none` and `ungraded` as separate outcomes. Use the actual cell verdicts
and disclose failed or ungraded cells when comparing hit rates.

Summarize the results in the user’s language. Include a verdict table
by model and scenario, latency breakdowns or bars, tool outcomes,
sample counts and the report path. Separate missing latency values
from zero and identify limitations such as a single scenario or noisy
transcription. Keep meeting text and tool content private.

Use `eventsLogPath` from the selected cell for troubleshooting. Inspect
milestones without dumping transcript or suggestion text.

```sh
jq -r '.cells[] | [.modelID, .scenarioID, .verdict, .eventsLogPath] | @tsv' "$out/report.json"
just ctl matrix view "$out/report.json"
```

See `docs/development-models.md` for the Portuguese meeting comparison.
