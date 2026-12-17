---
description: Run a model × scenario matrix using existing fixtures (or generate missing ones via /tocaia-fixture), parse JSONL results from `tocaiactl matrix run`, and render comparative tables + bar charts in the chat.
argument-hint: <models csv> <scenarios csv | tocaia3 | template name> [--config matrices/foo.json] [--temperature N] [--max-tokens N] [--reasoning-effort low|medium|high] [--no-color] [--fail-on-miss]
---

You are running a model × scenario matrix and reporting back. Use the
`tocaia-matrix-test` skill for the orchestration rules and
`tocaia-validation-harness` for harness invariants.

## Input

The user's matrix description and flags are in `$ARGUMENTS`.

## Steps

1. **Parse arguments.**
   - If `--config <path>` is present, load the matrix from that JSON
     and skip to Step 5. The config file is the canonical source.
   - Otherwise expect two positional CSV lists: `<models>` then
     `<scenarios>`. Optional flag overrides apply globally.
   - Aliases:
     - `tocaia3` → the three Tocaia baseline scenarios
       (`tocaia-fixture-recall-pt-br`,
       `tocaia-mcp-rollout-status-pt-br`,
       `tocaia-realtime-bump-status-pt-br`)
     - Models without `<provider>/` prefix default to `openai/`.
       Special: `grok-*` → `xai/`, `glm-*`/`qwen3-*`/`minimax-*` →
       `openrouter/`.

2. **Check fixtures.** For each scenario id, verify both
   `fixtures/<id>.wav` and `fixtures/<id>.json` exist. If any are
   missing, STOP and:
   - Print the missing list.
   - Ask the user whether to generate them via `/tocaia-fixture`
     (state the cost: ~2–3 cents per fixture for OpenAI TTS).
   - If yes, invoke `/tocaia-fixture` per missing fixture. Use the
     briefing from the user's matrix request as the source material.

3. **Check expectations.** For each scenario, check if
   `fixtures/<id>.expectations.json` exists. If not, warn that the
   cell will come back `ungraded` (only emit/skip/parse_fail/none —
   no HIT/MISS judgment). Offer to create one if the user described
   what a correct suggestion should mention.

4. **Pre-flight credentials.** Confirm `~/.tocaia/config.json` has
   `credentials.openai_api_key` set (STT + TTS). For each model, confirm
   the corresponding `apiKeyEnv` env var (or
   `credentials.llm_api_key` in config) is set. Stop if missing.

5. **Run.**
   ```sh
   ./bin/tocaiactl matrix run \
     --config matrices/<name>.json \
     --output-dir matrix-runs/<name>-$(date +%Y%m%d-%H%M%S)/
   ```
   Or inline:
   ```sh
   ./bin/tocaiactl matrix run \
     --models xai/grok-4.3,openai/gpt-5.4-mini \
     --scenarios tocaia-fixture-recall-pt-br,tocaia-mcp-rollout-status-pt-br \
     --temperature 0.2 \
     --max-tokens 2000 \
     --output-dir matrix-runs/<name>-<ts>/
   ```
   The runner spawns `tocaiactl meeting run` per cell sequentially.
   Cost: ~$0.05–0.15 per cell. For a 3×3 matrix, expect ~$0.50–1.50
   of credits.

6. **Read `report.json`.** The matrix runner writes:
   - `matrix-runs/<name>-<ts>/report.json` (canonical, machine-readable)
   - `matrix-runs/<name>-<ts>/report.txt` (pretty ANSI tables + bars)
   - `matrix-runs/<name>-<ts>/<model>-<scenario>-<uuid>.jsonl` per cell
   - `matrix-runs/<name>-<ts>/<model>-<scenario>-<uuid>.stderr` per cell

7. **Render markdown summary** in the chat (mimic the aesthetic the
   user has approved):

   - **Verdict matrix** — markdown table, rows=models, cols=scenarios,
     cells labeled by verdict (HIT/MISS/HALLU/SKIP/UNGRADED/PARSE_FAIL/ERROR).
   - **Latency breakdown** — table per cell with debounce, flush→tool1,
     roundtrip, tool→emit, total.
   - **Onde cada modelo gasta o tempo** — proportional bar chart per
     model using `▰▱` chars, sized to wall-clock total.
   - **Tool count** — table of calls / ok / err / iters per cell.
   - **Per-model aggregates** — hit rate, mean total latency.
   - **HIT previews** (when present) — title + first 200 chars of body
     per HIT cell.

8. **Offer next steps.**
   - `./bin/tocaiactl matrix view matrix-runs/<name>-<ts>/report.json`
     for interactive TUI drill-down.
   - Save the matrix as a named template under `matrices/<name>.json`
     if it was inline.
   - Create `fixtures/<id>.expectations.json` for any `ungraded` cells.

## Rules

- **Never invent verdicts.** The sidecar
  `fixtures/<id>.expectations.json` is the only source of HIT/MISS.
  Cells without expectations are `ungraded` — be explicit in the
  summary that these are emit-only judgments.
- **Always estimate cost before launching.** State expected dollar
  cost based on cell count.
- **Default provider mapping:** `grok-*` → `xai`, `glm-*`/`qwen3-*`/
  `minimax-*` → `openrouter`, everything else → `openai`. Always
  confirm with the user if ambiguous.
- **Run cells sequentially.** The runner starts one `meeting run` child at
  a time with a read-only settings snapshot and per-model overrides.
- **Don't echo credentials.** Never print API keys, even in
  diagnostics. `~/.tocaia/config.json` contents are sensitive.
- **Truncate suggestion bodies in chat.** Full text lives in
  `report.json` and per-cell JSONL files.
- **Use `tocaia3` or matrix template names** when the user gives them;
  don't expand if they meant a saved template.

## Examples

User: "roda matriz tuned no tocaia3"
→ Use `matrices/tuned-grok-vs-gpt.json` directly. Run it. Render.

User: "compara grok-4.4 vs gpt-5.4-mini nos 3 cenários com temp 0.2"
→ Inline matrix: `--models xai/grok-4.4,openai/gpt-5.4-mini
  --scenarios tocaia-fixture-recall-pt-br,...`
  `--temperature 0.2`. Save as `matrices/grok-4.4-vs-tuned.json`
  after success.

User: "testa esse novo modelo claude-sonnet-4-6 contra os baselines"
→ Likely `anthropic/` or `openrouter/anthropic/claude-sonnet-4-6`
  depending on what's set up. Ask if ambiguous.

User: "matriz openrouter completa"
→ Use `matrices/openrouter-models.json`.

## See also

- Skill: `tocaia-matrix-test` (full orchestration rules).
- Skill: `tocaia-validation-harness` (harness invariants).
- Slash command: `/tocaia-fixture` (fixture generation).
- Source: `TocaiaCore/Sources/TocaiaCore/Matrix/MatrixConfig.swift`,
  `TocaiaCore/Sources/tocaiactl/Commands/MatrixCommand.swift`.
