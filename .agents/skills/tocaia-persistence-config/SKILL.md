---
name: tocaia-persistence-config
description: Persistence, config file, permissions, and local credential-storage rules for Tocaia. Use when changing SwiftDataMeetingStore, ConfigFileStore, permissions, meeting records, user settings, or config schema.
---

# Tocaia Persistence and Config

Use this skill before changing meeting persistence, user configuration,
credential storage, permission status, or config schema.

The invariants below operationalize `INTENT.md` § *Principles* (local
by default), § *Trade-offs that are intentional* (SwiftData over
CoreData, JSON config at `~/.tocaia/config.json` over Keychain), and
the persistence lines in § *In scope (current)*. Anything that adds
cloud sync, multi-device storage, or moves credentials into Keychain
without resolving the dev-signing ACL churn is a direction change.

## Meeting memory

Current meeting memory uses SwiftData:

- `SwiftDataMeetingStore`
- `PersistenceContainer.shared`
- `MeetingRecord`
- `TranscriptSegmentRecord`
- `DecisionRecord`
- `ActionItemRecord`
- `LinkRecord`

`startMeeting` creates the meeting record. Final and partial transcript
segments are upserted by segment ID. `finalize` stores decisions, action
items, end time, and context brief when a meeting stops.

Use `MeetingStore` as the UI-facing contract. Do not read SwiftData directly
from views.

## Config file

`ConfigFileStore` owns `~/.tocaia/config.json`. It stores:

- OpenAI STT key;
- generic LLM key;
- LLM provider, base URL, and model;
- UI suggestion-card corner;
- UI language override;
- custom MCP servers.

The file is created with `0600` permissions inside a `0700` directory. Writes
are atomic through a temp file and replacement.

## Why not Keychain

Development builds may be ad-hoc signed. Each rebuild can produce a new code
signing identity, causing Keychain ACL prompts on every read. Tocaia uses a
plain JSON file for development reliability and transparency.

Do not claim the file is encrypted. Document the trade-off plainly.

## Permissions

`LivePermissionStore` reads:

- microphone authorization through AVFoundation;
- screen capture through CoreGraphics preflight/request APIs;
- system audio status by probing a Core Audio process tap.

Permission UI should refresh on app activation and explicit refresh. Opening
System Settings is injected through a `SystemSettingsOpener` so Core remains
free of AppKit.

## Schema rules

- Keep config changes additive when possible.
- Provide decode defaults for new optional sections.
- Tests must use temp files, not `~/.tocaia/config.json`.
- Never commit real config files, tokens, or user paths in fixtures.

## Validation

Focused checks:

```bash
cd TocaiaCore && swift test --filter ConfigFileStore
cd TocaiaCore && swift test --filter Permission
cd TocaiaCore && swift test
```

Manual checks:

- delete `~/.tocaia/config.json` in a disposable environment and relaunch;
- save keys through Settings or `tocaiactl`;
- hand-edit UI language or MCP config and confirm the app observes changes;
- verify keys are masked in UI and CLI output.

## See also

- `INTENT.md` § *Principles* (local by default), § *Trade-offs that are intentional* (SwiftData, JSON config over Keychain), § *Out of scope, intentionally* (cloud sync, Keychain).
- `docs/architecture/memory.md`
- `docs/architecture/privacy-permissions.md`
- `docs/development.md`
- `TocaiaCore/Sources/TocaiaCore/Persistence/`
- `TocaiaCore/Sources/TocaiaCore/Services/SwiftDataMeetingStore.swift`
