# Privacy and permissions

Tocaia asks for sensitive access. The UI must make capture and transmission visible.

## Permission matrix

`LivePermissionStore` refreshes permissions on activation and on
request from Settings. Onboarding covers microphone and system audio.
Screen capture is a separate opt-in.

| Permission | Access | Behavior |
| --- | --- | --- |
| Microphone | AVFoundation authorization | The microphone source captures the user’s voice during a meeting. |
| System audio | Core Audio process tap probe | The system source can include sound from other apps on the Mac. |
| Screen recording | CoreGraphics permission check and request | ScreenCaptureKit captures the main display on an enabled meeting trigger. |

Audio can continue with one available source. If both sources fail,
start rolls back or resume leaves the session paused.

## Data flow

- OpenAI Realtime receives audio in separate microphone and system
  sessions. Pause suspends transmission and releases capture devices.
- The selected chat provider can receive transcript text, input context,
  accepted-suggestion preferences and permitted MCP results. MCP servers
  receive tool arguments. Review server permissions and directory roots
  before a live session.
- With screen capture enabled and permission granted, recognized
  Portuguese or English phrases in final segments can trigger a
  main-display screenshot during listening. A 90-second cooldown
  limits repeats. OCR runs locally. PNG files live under
  `~/.tocaia/screenshots/` with meeting-specific subdirectories.
  Pause and stop cancel pending capture. Discarded images are cleaned up.
- Meeting memory stays in local SwiftData. Treat CLI recordings,
  cached fixtures, event logs and reports as sensitive.

## TCC development rules

For reliable development:

- run as a `.app` bundle;
- use stable Apple Development signing;
- launch through Finder or `open App.app` when testing permissions;
- avoid relying on ad-hoc signing for TCC behavior;
- avoid launching from Terminal/VS Code when validating which app owns a permission.

## Credential storage

Tocaia stores user config and API keys in `~/.tocaia/config.json` with `0600`
file permissions inside a `0700` directory. This is a deliberate development
trade-off. Ad-hoc-signed builds churn Keychain ACLs and can trigger password
prompts on every read.

Saved chat keys are scoped to endpoint origins. See
[credential resolution](../development.md#credential-resolution).
Keep local config, environment files and screenshots containing keys
private.

## Overlay privacy

Assume any visible window or card on a shared display may be captured.
Share a window or tab, use another monitor or turn on Stealth from the
menu bar to suppress incoming cards. Hide-all clears current windows
and cards while listening continues.

## Sharing mode policy

Target UI states:

| Mode | Meaning | Card behavior |
| --- | --- | --- |
| Safe | Not sharing or sharing a surface that excludes Tocaia | Normal card policy. |
| Caution | Sharing a window/tab but topology is uncertain | Consider menu bar notification or lower card aggressiveness. |
| Unsafe | Sharing entire display where card is visible | Suppress floating card; use menu bar/log fallback. |

## Hide-all requirements

Hide-all must:

- be global;
- work without network;
- work while STT or tools are stuck;
- dismiss cards and windows immediately;
- be visible in the menu bar popover;
- be documented in settings.

Current default shortcut:

```text
Control-Option-Command-H
```
