---
name: tocaia-validation-harness
description: Validate Tocaia fixtures, scenarios, terminal meetings and model matrices. Use when changing TocaiaCore/Fixtures/, Scenarios/, Meeting/, Matrix/, Audio/FileAudioCaptureService.swift, the corresponding tocaiactl commands or reproducible meeting artifacts.
---

# Tocaia Validation Harness

Read `INTENT.md` and `AGENTS.md`. See `docs/development.md` for current
commands, credential resolution, output files and model comparisons.
`just ctl` runs from `TocaiaCore/`. Use absolute paths or `../` for
repository-root inputs.

## Choose a validation path

| Path | Purpose | Runtime |
| --- | --- | --- |
| SwiftPM tests | Validate lifecycle, parsing, assertions and grading | Offline |
| `fixtures generate-audio --provider stub` | Check WAV and metadata generation with predictable tones | Offline |
| `fixtures generate-audio --provider openai` | Generate spoken fixtures for transcription | Live TTS |
| `scenarios run` | Evaluate a scripted meeting against expectations | Live STT and chat, with generated or cached audio |
| `meeting run` | Inspect lifecycle, transcript, suggestions and MCP events | Live STT and chat, with configured MCP servers |
| `matrix run` | Compare models over existing spoken WAVs | One live file meeting per cell |

Run live commands only for explicitly requested local validation. They
can spend provider credits and transmit audio, transcript and context.
Keep them out of CI. `scenarios run --tts-provider stub` changes TTS
alone. Sine tones are unsuitable for transcription checks.

## Offline validation

Run from the workspace root. Use a fresh directory for generated files.

```sh
just test-filter 'Fixtures|Scenarios|MeetingCoordinator|FileAudioCaptureService|Matrix|WAVReader'
dir=$(mktemp -d)
just ctl fixtures sample-script --language pt-BR --output "$dir/input.json"
just ctl fixtures generate-audio --script "$dir/input.json" --output "$dir" --provider stub
just ctl scenarios list-samples
just ctl matrix list-templates --dir ../matrices
```

For SwiftPM tests, inject isolated stores and test doubles such as
`ReplayTranscriptService`, `ScriptedSuggestionService` and
`StubTTSProvider`. Keep secrets, home-directory data and subprocesses
out of offline fixtures.

## Source map and invariants

Core paths below are relative to `TocaiaCore/Sources/TocaiaCore/`.
Corresponding CLI commands live in `TocaiaCore/Sources/tocaiactl/Commands/`.

### Fixtures and file playback

- `Fixtures/MeetingScript.swift` validates participant references,
  identifiers and required fields. Keep IDs safe as filename components.
- `Fixtures/FixtureGenerator.swift` emits `<script-id>.wav` and
  `<script-id>.metadata.json`. Check outputs against the input path
  before writing. Preserve 24 kHz mono signed 16-bit little-endian PCM.
- `Audio/FileAudioCaptureService.swift` exposes the same capture
  contract as live devices. File playback starts after subscriptions
  and STT. EOF must reach late listeners too.
- `Scenarios/AudioFixtureCache.swift` keys cached speech by encoded
  script, scenario ID, language and TTS provider/model.

### Scenarios

`Scenarios/Scenario.swift` embeds a `MeetingScript` and `expected`
fields for `transcriptContains`, `suggestionsShouldInclude`,
`minSuggestions` and `maxSuggestions`. Generate a complete example with
`just ctl scenarios sample --name pricing-architecture-review-pt-br`.
The English sample is `incident-postmortem-en-us`.

`ScenarioRunner` checks transcript expectations against final text.
Empty final transcription and service failures must fail validation.
The runner uses a live suggestion service without an MCP host. Use
`meeting run` to exercise MCP. `--fail-on-expectation` gives status 2
for unmet expectations.

### Meeting lifecycle

`Meeting/MeetingCoordinator.swift` serializes transitions. Its
`Components` accept services, language and input context. Subscribe to
segment and suggestion streams before starting those services. Pause
audio, STT and suggestions together. A failed audio resume leaves the
coordinator paused. Stop audio and suggestions, drain STT and its
forwarder, emit `stopped` and close the event stream. Test changes
against the GUI counterpart in `TocaiaUI.AppState` as well.

`Meeting/MeetingEvent.swift` defines JSONL envelopes. Every line
contains a `type` of `lifecycle`, `transcript`, `suggestion` or `error`
and exactly one matching payload. Add a discriminator test with each
new variant. Results go to stdout and diagnostics to stderr.

`meeting run --audio-source mic` uses live microphone and system
capture. `--audio-source file:<path>` uses a spoken fixture. The
`--live-grace-seconds` interval follows EOF. `--events-log` replaces
the selected file. Keep inputs and outputs distinct.

### Matrices

`Matrix/` validates expectations and consumes the meeting JSONL stream.
Keep per-model connection settings in memory. Pass credential variable
names via `apiKeyEnv` and `--api-key-env`. Verify the origin of each
endpoint. Keep raw credentials out of arguments, logs and reports.

Require a nonempty final transcript and ordered `listening`,
`audio_eof` and `stopped` events. Invalid expectations fail preflight.
Missing required suggestions produce `MISS`. Malformed output and
failed processes produce `ERROR`. Treat events, recordings and reports
as private meeting data.

## Review

Use `tocaia-harness-reviewer` for changes across fixture generation,
scenario checks, coordinator lifecycle or matrix grading. See
`docs/agents.md` and `docs/architecture/audio-stt.md` for related
boundaries. Keep the Codex and Claude harness guides aligned.
