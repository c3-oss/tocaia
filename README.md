[![CI][ci-shield]][ci-url]
[![Release][rel-shield]][rel-url]
[![GitHub tag][tag-shield]][tag-url]

# Tocaia

A meeting assistant for your Mac's menu bar. Start a meeting and Tocaia
transcribes both sides of the conversation. When someone asks which
pull request fixed a bug or what the team decided last week, a small
card can bring the answer into view while you stay in the call.

**[Download Tocaia for Mac (.dmg)][download]** · [Homebrew](#homebrew) · [All releases][tag-url] · [User guide][docs-usage]

Requires an Apple Silicon Mac running macOS Tahoe 26 or later and an
OpenAI API key with access to Realtime transcription. Your API provider
bills usage to your account.

[ci-shield]: https://img.shields.io/github/actions/workflow/status/c3-oss/tocaia/ci.yml?label=ci&logo=github&style=flat-square
[ci-url]: https://github.com/c3-oss/tocaia/actions/workflows/ci.yml
[rel-shield]: https://img.shields.io/github/actions/workflow/status/c3-oss/tocaia/release.yml?label=release&logo=github&style=flat-square
[rel-url]: https://github.com/c3-oss/tocaia/actions/workflows/release.yml
[tag-shield]: https://img.shields.io/github/tag/c3-oss/tocaia.svg?logo=git&logoColor=FFF&style=flat-square
[tag-url]: https://github.com/c3-oss/tocaia/releases
[download]: https://github.com/c3-oss/tocaia/releases/latest/download/Tocaia-macOS-arm64.dmg

## Install

### Disk image

1. [Download and open the DMG][download].
2. Drag **Tocaia** onto the **Applications** shortcut in the window.
3. Eject the disk image and open Tocaia from Applications.

The disk image includes a Developer ID signature and a stapled Apple
notarization ticket. [Download the SHA-256 checksum][checksum] to verify it.

[checksum]: https://github.com/c3-oss/tocaia/releases/latest/download/Tocaia-macOS-arm64.dmg.sha256

### Homebrew

Install from the [Tocaia tap](https://github.com/c3-oss/homebrew-tocaia).

```sh
brew tap c3-oss/tocaia
brew trust --cask c3-oss/tocaia/tocaia
brew install --cask c3-oss/tocaia/tocaia
```

Run `brew upgrade --cask tocaia` to update.

## Your first meeting

Allow microphone and system audio access during setup. Check
**Settings → Privacy** in Tocaia if either source is unavailable.
Screen capture is optional and has a separate permission.

1. Open **Settings → AI Tools**. Save your OpenAI transcription key
   and select **Test**. For live suggestions and summaries, also set
   up a chat provider, model and key. You can use transcription alone.
2. Choose **Meeting Review** from the menu bar. Select the language
   people will speak, add any helpful context and start the meeting.
   The audio meters show which sources are active.
3. Look for a suggestion card when a question comes up. You can
   [connect read-only tools](docs/architecture/mcp.md) to look up
   information in other systems.
4. Choose **Pause** to suspend audio capture, transcription and
   suggestions. Hiding the windows keeps capture running.
5. Choose **Stop** to finish. In **Meeting Review**, open the saved
   meeting to read its transcript and any summary, decisions or
   action items. You can search past meetings by title or participant.

### Where your data goes

Capture begins when you start a meeting. Tell participants about
transcription and obtain the permissions you need before starting.
Tocaia sends microphone and system audio to OpenAI in separate Realtime
sessions. When enabled, suggestions and summaries send meeting text
and context to your chat provider. Connected tools receive lookup
requests. Tocaia stores meeting history locally on your Mac.

See [permissions and privacy](docs/architecture/privacy-permissions.md)
and [configuration](#configuration) for details.

[![Meeting Review window mockup](docs/design/mocks/control-window.png)](docs/design/mocks.md)

## Surfaces

tocaia runs as a regular Dock app with a persistent menu-bar extra.
Closing every window keeps the process alive.

| Shortcut                  | Action                                  |
| ------------------------- | --------------------------------------- |
| Menu bar icon             | Open Meeting Review, pause / resume, toggle Stealth |
| `Cmd-Shift-1`             | Open the Meeting Review window (now + history) |
| `Cmd-Shift-2`             | Open the Debug panel (only when enabled in Settings → General → Advanced) |
| `Control-Option-Command-H`| Hide everything (panic key)             |
| `Control-Option-Command-Return` | Mark the visible top suggestion useful |

Customize both global shortcuts in **Settings → Shortcuts**.

The opt-in Debug panel shows source health, transcription events,
suggestion activity and MCP diagnostics. See the
[surface reference][docs-usage] for more detail.


## Debug CLI

`tocaiactl` lives in `TocaiaCore` and exercises the same services the
app uses. It is the fastest way to test MCP, LLM, and credential flows
without launching the GUI.

```sh
just ctl --help
just ctl matrix list-templates --dir ../matrices
just ctl creds get --provider llm
```

`just ctl` runs from `TocaiaCore/`. See the
[development guide][docs-development] for offline fixtures and
opt-in live MCP, transcription and model comparisons. CLI results go
to stdout and diagnostics go to stderr.


## Configuration

Local secrets and user config live in `~/.tocaia/config.json` (mode
`0600`, inside a `0700` directory). Never commit it. Never commit `.env`.

The GUI reads credentials from the config file. `tocaiactl` accepts
explicit overrides and limits automatic key selection to matching
origins. CLI transcription uses the OpenAI environment key or the
saved OpenAI key. See
[credential resolution](docs/development.md#credential-resolution)
for chat, TTS and custom endpoints.

New configurations use OpenAI `gpt-5.4-mini` for chat. Existing
configurations keep the saved model. In a [seven-model Portuguese
meeting comparison](docs/development-models.md#repeated-audio-comparison),
GPT 5.4 mini answers fastest by median delay. Gemini 3.5 Flash Lite
delivers one correct card per replay with no extra cards. See the
[provider presets](docs/development.md#chat-model-presets) for defaults.

| Variable                       | Effect                                              |
| ------------------------------ | --------------------------------------------------- |
| `TOCAIA_USE_STUBS=1`           | Run a demo with in-memory settings and simulated services.   |
| `TOCAIA_OPENAI_API_KEY`        | OpenAI key (`tocaiactl` only; the GUI reads keys from config). |
| `TOCAIA_LLM_API_KEY`           | Generic chat-completions key (`tocaiactl` only).    |
| `TOCAIA_OPENROUTER_API_KEY`    | OpenRouter provider key (`tocaiactl` only).         |
| `TOCAIA_XAI_API_KEY`           | xAI provider key (`tocaiactl` only).                |
| `TOCAIA_MCP_NOTES_DIR`         | Root directory for default MCP filesystem/ripgrep servers. |

For development launch options, see [`docs/usage.md`][docs-usage].


## Build from source

The app target in `Tocaia/` wires together `TocaiaUI/` (SwiftUI and
AppKit) and `TocaiaCore/` (audio, transcription, tools, storage and CLI).
See [INTENT.md](INTENT.md) for the product scope.

tocaia uses [`just`][just] from the workspace root. Xcode 26+ on macOS
Tahoe is required for the SwiftUI and Core Audio APIs the app depends
on.

```sh
just build       # Debug app build into ./build/
just open        # build + launch ./build/Build/Products/Debug/Tocaia.app
just core        # swift build inside TocaiaCore
just ui          # swift build inside TocaiaUI
just clean       # remove build/ and SwiftPM .build/ directories
just resolve     # resolve workspace SwiftPM packages
just build-ctl   # release tocaiactl binary at ./bin/tocaiactl
```

Run the package tests and repository checks from the workspace root.

```sh
(cd TocaiaCore && swift test)
(cd TocaiaUI && swift test)
just test-filter MCP
just lint
```

CI tests both packages, runs the lints and builds Release through
`Tocaia.xcworkspace` with `CODE_SIGNING_ALLOWED=NO`. The
[development guide][docs-development] covers local configuration,
validation and dependency policy.


## Documentation map

```text
INTENT.md                            philosophy, scope, trade-offs (read first)
README.md                            you are here
AGENTS.md                            operational guide for repo contributors
CLAUDE.md                            pointer for Claude Code agents

docs/
├── README.md                        documentation index and hierarchy
├── agents.md                        AI-agent orientation (full)
├── concepts.md                      product vocabulary and boundaries
├── usage.md                         running and exercising the app
├── development.md                   local workflow and extension points
├── development-models.md            model comparison and reproduction
├── implementation-plan.md           current, superseded, and open work
├── architecture/                    app, core, audio/STT, intelligence, memory, MCP, privacy
├── design/                          product direction, surfaces, mocks, mock prompts
└── reference/                       source briefings and background analysis
```

[docs-usage]: docs/usage.md
[docs-development]: docs/development.md
[just]: https://github.com/casey/just


## For AI agents

If you are an AI agent working on this repo, orient yourself in this
order:

1. [`INTENT.md`](INTENT.md) — read it end-to-end before proposing anything.
2. [`AGENTS.md`](AGENTS.md) — operational guide (paths, commands, conventions).
3. [`docs/agents.md`](docs/agents.md) — deeper orientation, decision
   checklist, where each specialist agent lives.

Shared specialist roles, skills and task prompts live in `.agents/`.
Codex and Claude Code load the roles through `.codex/agents/` and
`.claude/agents/`. Report any broken references to `INTENT.md`.


## Releases

The [release workflow][release-workflow] tests the tagged version,
signs the app and disk image, then checks Apple’s notarization ticket
and the mounted app before publishing the DMG and checksum. See the [distribution guide](docs/distribution.md)
for signing setup and release checks.

[release-workflow]: .github/workflows/release.yml


## License

To the extent possible under law, [Caian Ertl][me] has waived __all
copyright and related or neighboring rights to this work__. In the
spirit of _freedom of information_, I encourage you to fork, modify,
change, share, or do whatever you like with this project! [`^C ^V`][kopimi]

[![License][cc-shield]][cc-url]

[me]: https://github.com/upsetbit
[cc-shield]: .github/assets/cc-0.svg
[cc-url]: https://creativecommons.org/publicdomain/zero/1.0/
[kopimi]: https://kopimi.com
