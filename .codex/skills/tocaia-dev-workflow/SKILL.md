---
name: tocaia-dev-workflow
description: Local development workflow for the Tocaia repository. Use when orienting in the codebase, choosing validation commands, changing project tooling, or updating repository documentation.
---

# Tocaia Dev Workflow

Use this skill for repository orientation, command selection, validation,
dependency decisions, and documentation hygiene.

Read `INTENT.md` end-to-end before changing scope, architecture, or
dependencies. It is the source of product direction and the postures
behind every trade-off. The rules below explain *how*; INTENT explains
*why* and *what is and is not in scope*.

## Repository shape

Tocaia is a native macOS app built from `Tocaia.xcworkspace`.

- `Tocaia/` - thin app target: `@main`, `AppDelegate`, assets,
  localization, entitlements.
- `TocaiaCore/` - SwiftPM package for models, service protocols, live/stub
  implementations, audio, STT, LLM, MCP, persistence, credentials, tests,
  and the `tocaiactl` executable.
- `TocaiaUI/` - SwiftPM package for SwiftUI scenes, `AppState`, windows,
  settings, menu bar, suggestion panel, hotkeys.
- `docs/` - operational manual, architecture, design, agent orientation.

Hard layering rules:

- `TocaiaCore` imports no SwiftUI and no AppKit.
- `TocaiaUI` imports `TocaiaCore`; the app target imports `TocaiaUI`.
- Core Audio, persistence, networking, and provider DTOs stay out of UI.
- UI-visible strings live in `TocaiaUI` or `Tocaia/Localizable.xcstrings`.

## Commands

Use `just` from the repository root:

```bash
just build       # Debug Xcode build
just open        # build + open Tocaia.app
just clean       # remove build/ and SwiftPM build folders
just resolve     # resolve workspace dependencies
just core        # swift build in TocaiaCore
just ui          # swift build in TocaiaUI
just ctl ...     # run the tocaiactl debug CLI
just build-ctl   # release CLI binary at ./bin/tocaiactl
```

Core tests:

```bash
cd TocaiaCore && swift test
cd TocaiaCore && swift test --filter MCPHostService
```

## Validation lanes

Smallest useful check first:

- Core model/service change: `cd TocaiaCore && swift test`.
- MCP change: `cd TocaiaCore && swift test --filter MCP`.
- Permission change: `cd TocaiaCore && swift test --filter Permission`.
- UI package change: `just ui`.
- App shell or Xcode project change: `just build`.
- CLI change: `just ctl --help` plus a focused command such as
  `just ctl llm complete --provider openai --prompt ping`.
- Documentation-only change: verify links/paths manually and run lints if
  available.

## Implementation rules

- Keep `AppState` as the service composition root.
- Live services are default. Stubs are opt-in through `TOCAIA_USE_STUBS=1`.
- Public service protocols live in `TocaiaCore/Sources/TocaiaCore/Services/`.
- Add live and stub behavior side by side when a new protocol is introduced.
- Domain models should stay additive and `Sendable` where practical.
- Do not add dependencies unless existing platform APIs or local helpers are
  insufficient.
- Xcode's `Package.resolved` is authoritative:
  `Tocaia.xcworkspace/xcshareddata/swiftpm/Package.resolved`.

## Documentation rules

Update docs in the same change when altering public protocols, domain models,
window behavior, shortcuts, permissions, config, MCP, or command behavior.

Entry-point and architecture pages describe current code. Planning pages may
describe target work, but must label completed, superseded, and open items.

## See also

- `INTENT.md` - product direction, scope, trade-offs. Rank 1 in the hierarchy of truth.
- `AGENTS.md` - canonical repository guide.
- `docs/agents.md` - agent orientation and specialist routing.
- `docs/development.md` - local workflow details.
- `docs/architecture/README.md` - implementation map.
