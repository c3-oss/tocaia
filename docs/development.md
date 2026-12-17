# Development

Local contributor guide for Tocaia.

## Repository shape

```text
Tocaia.xcworkspace
├── Tocaia.xcodeproj
├── Tocaia/
│   ├── TocaiaApp.swift
│   ├── AppDelegate.swift
│   ├── Localizable.xcstrings
│   └── Tocaia.entitlements
├── TocaiaCore/
│   └── Sources/TocaiaCore/
└── TocaiaUI/
    └── Sources/TocaiaUI/
```

## Packages

| Package | Role |
| --- | --- |
| `TocaiaCore` | Domain models, service protocols, live/stub implementations, persistence, audio/STT, LLM, MCP, and `tocaiactl`. No SwiftUI or AppKit. |
| `TocaiaUI` | SwiftUI scenes, components, windows, `AppState`, hotkey binding, suggestion panel controller, settings. |
| `Tocaia` app target | Thin app shell: `@main`, `AppDelegate`, assets, localization, entitlements. |

## Tooling

Use the root `.justfile`:

```sh
just build
just open
just clean
just resolve
just core
just ui
just ctl --help       # show debug CLI commands
just test-filter MCP  # run matching core tests
just lint             # check strings, scenes and settings
just build-ctl        # release build of the CLI at ./bin/tocaiactl
```

CI tests both packages, checks localization, scenes and settings, and builds the app in Release using the workspace lockfile.

## Local environment (`.env`)

For local CLI overrides, copy `.env.example` to a private `.env` and
export the selected values in your shell. The live GUI reads keys from
its config file. Keep `.env` out of version control.

## Local config file (`~/.tocaia/config.json`)

`ConfigFileStore` stores credentials, providers, card preferences and
custom MCP servers as plain JSON. It creates the directory with mode
`0700` and writes the file with mode `0600`. Treat the file as a secret,
including OAuth credentials under `mcp.custom_servers`.

Disk updates read the latest snapshot under an advisory lock on
`.config.json.lock`, sync the temporary file and replace the file
atomically. The store watches its directory and checks the version
on read. During an incomplete edit, readers keep the last valid settings
and the stream publishes the next valid change. Removing the file
restores defaults. OpenAI key rotation reconnects
active transcription, or defers reconnection until a paused meeting
resumes. Removing the key pauses live capture until the user restores
credentials and resumes. Stub sessions and temporary provider overrides
use in-memory stores.

The version 1 example uses placeholders for both keys.

```json
{
  "version": 1,
  "credentials": {
    "openai_api_key": "<speech key>",
    "llm_api_key": "<chat key>",
    "llm_api_key_origin": "https://api.openai.com"
  },
  "llm": {
    "provider_id": "openai",
    "base_url": "https://api.openai.com/v1",
    "model": "gpt-5.4-mini"
  },
  "tts": {
    "provider_id": "openai",
    "base_url": "https://api.openai.com/v1",
    "model": "tts-1"
  },
  "ui": {
    "language": null,
    "suggestion_card_corner": "bottom_trailing",
    "suggestion_auto_dismiss_seconds": 15,
    "suggestion_max_visible": 4
  },
  "mcp": {
    "custom_servers": []
  }
}
```

### Chat model presets

A new configuration selects OpenAI by default. The provider presets
supply a starting model for each endpoint. Existing configurations
keep their saved model and provider.

| Provider | Chat model |
| --- | --- |
| OpenAI | `gpt-5.4-mini` |
| xAI | `grok-4.7` |
| OpenRouter | `anthropic/claude-haiku-5.5` |

The [Portuguese benchmarks](development-models.md) compare response
time, correct answers and extra cards. To try the Gemini model with
the fewest extra cards in this sample, select OpenRouter and enter
`google/gemini-3.5-flash-lite`. Speech transcription and TTS have
independent model settings.

### Credential resolution

The GUI and `tocaiactl creds` use the same credential slots. The chat
key belongs to `credentials.llm_api_key_origin`, the lowercased HTTP(S)
scheme and host with any non-default port. The base URL accepts a path and excludes
user credentials, query strings and fragments. For an existing unscoped key,
the store infers its origin from `llm.base_url`. Supply a new key when
changing a configured chat origin.

`tocaiactl` takes connection settings from command flags, then environment
variables, then the matching saved provider and finally provider defaults.
Use `TOCAIA_LLM_BASE_URL` and `TOCAIA_LLM_MODEL` for chat, or
`TOCAIA_TTS_BASE_URL` and `TOCAIA_TTS_MODEL` for TTS. These overrides
apply to the invocation.

- **STT** uses `TOCAIA_OPENAI_API_KEY` or the saved OpenAI key.
- **TTS** accepts an explicit `--api-key`. The stock OpenAI endpoint
  also accepts the STT key sources. A custom TTS origin requires an
  explicit key. In `scenarios run`, `--api-key` and `--base-url` select
  TTS credentials and endpoint.
- **Chat** accepts explicit credentials, a provider environment key
  at its stock origin, then `TOCAIA_LLM_API_KEY` at the configured
  chat origin. Saved keys follow, with the saved OpenAI key first at
  the stock OpenAI origin and the saved chat key at its bound origin.
  `TOCAIA_LLM_BASE_URL` or the saved chat URL sets the origin for
  `TOCAIA_LLM_API_KEY`.

`meeting run --api-key-env` and matrix `apiKeyEnv` take the variable
name. Use the stock provider variable for its stock endpoint or pair
a custom key such as `TOCAIA_CUSTOM_LOCAL_API_KEY` with
`TOCAIA_CUSTOM_LOCAL_BASE_URL`. Custom variables follow
`TOCAIA_CUSTOM_<NAME>_API_KEY` or `TOCAIA_CUSTOM_API_KEY` and use the
generic chat origin when the matching base URL variable is absent.
Keep secrets out of command lines. Chat requests follow redirects
only within the same origin.

## Debug CLI (`tocaiactl`)

Run `just ctl` from the repository root. The recipe changes directory
to `TocaiaCore/`, so use absolute paths or prefix repository paths with
`../`. Results go to stdout and diagnostics go to stderr.

```sh
just ctl --help
just ctl creds get --provider llm
just ctl scenarios list-samples
just ctl matrix list-templates --dir ../matrices
```

Pipe one line to `just ctl creds set --provider openai --key -` for
speech or `just ctl creds set --provider llm --key -` for chat.
`creds get` masks values by default.

For explicit local integration checks, the following commands launch
configured servers or contact the selected provider. `mcp probe` uses a
temporary filesystem root and a read-only tool list. Use `--scratch-dir`
to select a dedicated directory whose contents are safe to disclose.

```sh
just ctl mcp servers
just ctl mcp tools --server filesystem
just ctl mcp call --server filesystem --tool list_allowed_directories --args '{}'
just ctl mcp probe --provider xai
just ctl llm complete --provider openai --prompt "ping"
```

`llm complete` and `mcp probe` require a valid final text response to
succeed. `mcp probe --max-iter` takes a positive limit. A tool request
on the last iteration fails the probe. `mcp call` exits nonzero if
the server returns a tool error.

Use SwiftPM tests and stub fixture generation for automated checks.
Run scenarios, terminal meetings and matrices only for explicitly
requested local validation. They use live speech and chat services
and can incur charges. Treat recordings, JSONL, reports and cached
audio as private meeting data.

### Meeting-audio fixtures

`fixtures generate-audio` renders a `MeetingScript` as 24 kHz mono
S16LE `<script-id>.wav` plus `<script-id>.metadata.json` containing
turns, timings and provider details. Output paths are checked for
collisions with the input script. Scripts need at least one turn.

```sh
dir=$(mktemp -d)
just ctl fixtures sample-script --language pt-BR --output "$dir/input.json"
just ctl fixtures generate-audio --script "$dir/input.json" --output "$dir" --provider stub
```

`--provider stub` generates deterministic sine tones for offline testing.
For speech, use `--provider openai` with a configured key. OpenAI TTS
defaults to `tts-1` and bills for generation. The script supports
per-participant voices.

### Scenario harness

`scenarios run` renders or reuses audio and drives `MeetingCoordinator`
with `FileAudioCaptureService`, OpenAI Realtime transcription and a
live `LLMSuggestionService` without an MCP host. Transcript expectations
use final segments only. Missing final text and service failures fail
validation. `--tts-provider stub` changes just the input
audio to tones. The rest of the pipeline stays live.

```sh
dir=$(mktemp -d)
just ctl scenarios sample --name pricing-architecture-review-pt-br --output "$dir/scenario.json"
just ctl scenarios run --scenario "$dir/scenario.json" --output "$dir" --no-cache --fail-on-expectation
```

The output directory holds the WAV and metadata plus
`<scenario-id>.report.json` and `<scenario-id>.report.txt`. Cache hits
use the content-derived cache filenames. Reports include transcription,
suggestions, expectation results and timings.

Flags:

- `--cache-dir <dir>` reuses generated audio across runs (key includes script bytes, language, and provider/model). Default is `~/.cache/tocaia/fixtures/`. Pass `--no-cache` to bypass.
- `--speedup <n>` paces WAV playback from `0.1` to `4.0` (default `1.0`). Higher speedups can confuse the Realtime VAD into a single final segment.
- `--live-grace-seconds <n>` waits after audio EOF before stopping (default `60.0`) so late STT finals, the suggestion debounce, and a live LLM flush can complete before the coordinator stops.
- `--language pt-BR|en-US` overrides the scenario's language hint for STT.
- `--input-context "…"` seeds `LLMSuggestionService` with meeting context.
- `--fail-on-expectation` exits with status `2` when any expectation fails.

### Terminal meeting emulator

`meeting run` uses `MeetingCoordinator` to drive the same audio,
transcription and suggestion services as the app. It boots MCP and emits
events as JSONL or human-readable text. The GUI owns its lifecycle through
`AppState`, including SwiftData persistence and summarization.

The default `mic` source captures microphone and system audio.

```sh
just ctl meeting run --language pt-BR --input-context "Reunião de arquitetura" --max-runtime 60
```

To replay the spoken WAV generated by the scenario example, use the
same `dir` variable and the file source.

```sh
just ctl meeting run \
  --audio-source "file:$dir/pricing-architecture-review-pt-br.wav" \
  --speedup 1.5 --output jsonl
```

When the file source reaches EOF the coordinator emits a `lifecycle:audio_eof` event, waits `--live-grace-seconds` (default `60.0`), then emits `lifecycle:stopped` and exits.

Each JSONL event includes a type and matching payload.

```jsonl
{"type":"lifecycle","lifecycle":{"kind":"listening","elapsedSeconds":0.00}}
{"type":"transcript","transcript":{"speaker":"You","text":"...","elapsedSeconds":1.2,"isFinal":true}}
{"type":"suggestion","suggestion":{"title":"Plano de rollout","body":"...","reason":"...","elapsedSeconds":3.1}}
{"type":"lifecycle","lifecycle":{"kind":"audio_eof","elapsedSeconds":42.0,"detail":"file_source_complete"}}
{"type":"lifecycle","lifecycle":{"kind":"stopped","elapsedSeconds":47.5}}
```

Select chat settings with `--provider`, `--model`, `--base-url` and
`--api-key-env`. `--config-file` selects a read-only snapshot. It includes
the default MCP servers, custom stdio servers and HTTP servers with
anonymous or bearer access. Each child reports how many OAuth servers
it skips on stderr. Use `meeting run` with the default persistent store
for OAuth so token rotation reaches disk. Speech uses its own OpenAI
credentials.
`--events-log` replaces the selected output file and rejects paths
shared with the audio input or config.

### Matrix tests

The [preset matrix](../matrices/meeting-recall.json) and
[Gemini matrix](../matrices/meeting-recall-gemini.json) share the
`latency-pt-br` audio fixture. Follow the [replay instructions](development-models.md#reproduce-the-audio-comparison)
to run either group or repeat all seven models. The CLI grades the first
card. The [audio comparison](development-models.md#repeated-audio-comparison)
also checks later answers and counts extra cards from the event logs.

`matrix run` executes one `meeting run --audio-source file:…` per
model and scenario. Each child receives the selected settings path,
provider, endpoint, model and credential variable name. `--config`
selects a matrix template and `--config-file` selects the settings. The saved
configuration stays intact. Use trusted matrix templates and verify
their endpoint and environment variable choices before running them.

Prepare a spoken `<scenario-id>.wav` in the fixtures directory for
each scenario in the template. The following example writes
`report.json` and `report.txt` and opens the interactive viewer.

```sh
just ctl matrix sample-config
just ctl matrix list-templates --dir ../matrices
just ctl matrix run --config ../matrices/tuned-grok-vs-gpt.json \
  --fixtures-dir ../fixtures --output-dir ../matrix-runs/tuned
just ctl matrix view ../matrix-runs/tuned/report.json
```

For a smaller custom matrix, use a JSON file following `MatrixConfig.swift`.

```json
{
  "name": "two-scenario-comparison",
  "models": [
    { "id": "grok-4.7", "providerID": "xai", "baseURL": "https://api.x.ai/v1",
      "apiKeyEnv": "TOCAIA_XAI_API_KEY", "temperature": 0.2, "maxTokens": 2000 },
    { "id": "gpt-5.4-mini", "providerID": "openai", "baseURL": "https://api.openai.com/v1",
      "apiKeyEnv": "TOCAIA_OPENAI_API_KEY", "maxTokens": 2000, "reasoningEffort": "low" }
  ],
  "scenarios": [
    { "id": "tocaia-fixture-recall-pt-br" },
    { "id": "tocaia-mcp-rollout-status-pt-br" }
  ],
  "shared": {
    "speedup": 1.5, "language": "pt-BR", "liveGraceSeconds": 60,
    "inputContext": "The GitHub organization is c3-oss and the main repository is tocaia."
  }
}
```

To grade each cell, add an optional `<scenario-id>.expectations.json`
beside the WAV file. For example, the following checks for a reference
to PR 42 and the file source.

```json
{ "transcriptMustMatch": ["file source", "which PR"],
  "mustMatch": ["PR\\s*#?42", "file source"],
  "mustNotMatch": ["deprecated-shim.*201"],
  "requireSuggestion": true }
```

An emitted suggestion without a sidecar is `UNGRADED`. Missing
required suggestions count as `MISS`. Unknown expectation fields,
invalid regexes and inconsistent tool counts fail preflight.
`--fail-on-miss` returns a nonzero status for `MISS`, `HALLU`,
`PARSE_FAIL` and `ERROR`. `--report-format` accepts `json`, `text`
or `both`.

A valid playback has ordered `listening`, `audio_eof` and `stopped` events
and nonempty speech ending in a final segment for each speaker.
Use `transcriptMustMatch` to require evidence from specific parts of the
audio. Every pattern must match the combined final text, with normalized
whitespace and case-insensitive matching. Missing evidence produces
`ERROR` even when the first card matches `mustMatch`.

The report records LLM failures after the first card in
`cells[].diagnostics` and keeps that card's verdict. Explicit runtime
errors, failed processes, invalid logs and incomplete playback produce
`ERROR`. Each cell gets distinct JSONL and stderr files.

The timeout budget is playback duration plus the live grace period and
the greater of 90 seconds or 10% of playback duration. On timeout the
runner sends `SIGTERM`, allows five seconds for meeting and MCP shutdown
and force-stops a stuck child. It records `ERROR` and continues. Sending
`SIGTERM` to the matrix runner ends the active cell and cancels the queue.

Matrix flags override the model entry. Omitted temperature, token limit
and reasoning effort use the meeting defaults (0.2, 2,000 and low).
The runner sets these variables per child, clearing inherited tuning.
It passes the model and endpoint as arguments. `TOCAIA_LLM_BASE_URL`
still scopes the generic chat key. The chat client applies model-specific
request options.

`tocaiactl matrix view <report.json>` opens an interactive SwiftTUI viewer: arrow keys / Tab to navigate cells, Enter to focus, the detail pane shows verdict + latency breakdown + suggestion text + per-cell event log path.

## Dependency policy

Current external dependencies:

| Dependency | Used for |
| --- | --- |
| `sindresorhus/KeyboardShortcuts` | Global hide-all and Useful shortcuts. |
| `modelcontextprotocol/swift-sdk` | MCP host, client, and test fixture support. |
| `swift-argument-parser` | `tocaiactl` command-line interface. |
| `rensbreur/SwiftTUI` | `tocaiactl matrix view` interactive TUI viewer (tocaiactl target only; core library does not link it). |

Commit `Tocaia.xcworkspace/xcshareddata/swiftpm/Package.resolved` for
the app workspace and each package’s `Package.resolved` for standalone
SwiftPM builds.

Keep dependencies low. This is a native macOS app; avoid adding cross-platform UI frameworks or web runtimes.

## Service replacement pattern

`AppState` owns service instances through protocols:

```swift
public var audio: any AudioCaptureService
public var transcript: any TranscriptService
public var suggestions: any SuggestionService
public var meetings: any MeetingStore
public var suggestionFeedback: any SuggestionFeedbackStore
public var telemetry: any DebugTelemetryStore
public var permissions: any PermissionStore
public var hideAll: any HideAllController
public var mcpHost: any MCPHostService
public var screenshotCapture: any ScreenshotCaptureService
```

Current defaults are live services. Set `TOCAIA_USE_STUBS=1` to construct the stub stack for UI-only development, demos, or screenshots.

## Adding a real implementation

1. Add or extend models in `TocaiaCore/Sources/TocaiaCore/Models/`.
2. Add the service implementation next to the protocol in `TocaiaCore/Sources/TocaiaCore/Services/` or in a focused subsystem package if it becomes large.
3. Keep UI-visible state flowing through the existing protocol shape or deliberately update the protocol and docs together.
4. Inject the real implementation through `AppState` initialization.
5. Keep all UI updates on the `MainActor`.

## Concurrency rules

- Core Audio callbacks must not call actors, perform network work, write SwiftData, or allocate heavily.
- Use `AsyncStream` or `AsyncThrowingStream` at subsystem boundaries.
- Use actors for shared mutable state such as meeting context, memory, and client sessions.
- Apply backpressure deliberately; do not let audio queues grow unbounded.
- Old retrieval results should be discarded when the meeting context has moved on.

## Localization

The packages use `defaultLocalization: "en"`. Keep English and Brazilian Portuguese UI strings in `Tocaia/Localizable.xcstrings` in sync. Run `just lint-localizable` to catch duplicate keys.

## Documentation expectations

Update docs when you change:

- public service protocols;
- domain models;
- scenes or window behavior;
- shortcuts;
- permission behavior;
- mock assets;
- implementation phase assumptions.
