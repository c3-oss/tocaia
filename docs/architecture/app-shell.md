# App shell

The app shell is the boundary between SwiftUI surfaces and macOS lifecycle behavior.

## Current entry point

`Tocaia/TocaiaApp.swift` wires six scenes:

| Scene | Purpose |
| --- | --- |
| `MenuBarScene` | Menu bar item and popover. |
| `MeetingsScene` | Live session controls and saved meetings. |
| `DebugScene` | Debug panel. |
| `SettingsScene` | macOS Settings scene. |
| `OnboardingScene` | First-launch permission flow. |
| `BootstrapScene` | Startup helpers for dev/test window opening. |

`AppState` is created once in the SwiftUI `App` initializer, stored in `AppStateBridge`, and injected into each scene.

## AppDelegate

`Tocaia/AppDelegate.swift` owns AppKit-only lifecycle pieces:

- attaches `SuggestionPanelController` to the app’s configuration and services
- installs global shortcuts via `HotkeyBinder` and tracks windows for hide-all in live mode
- keeps the process alive when windows close
- waits for async shutdown when quitting

## Dock app + menu bar extra

Tocaia runs as a regular Dock app (`LSUIElement = NO`). The persistent
menu bar entry uses `MenuBarExtra` with `.menuBarExtraStyle(.window)`.
The popover shows status, warnings, recent suggestions, pause/resume,
window actions, hide-all, Stealth and Quit. Start and stop live in the
Meeting Review window.

## Windows

| Window | Scene ID | Default size | Purpose |
| --- | --- | --- | --- |
| Meeting Review | `meetings` | 980 x 720 | Live session controls and saved meetings. |
| Debug | `debug` | 980 x 640 | Pipeline inspection. |
| Onboarding | `onboarding` | system-managed | First-launch permission flow. |
| Settings | macOS Settings | system-managed | Preferences. |

## Suggestion panel

`SuggestionPanelController` observes suggestions, hide-all events and
card settings. `SuggestionStackModel` tracks visible cards, expiration
and hover state. The controller fits one nonactivating `NSPanel` per
visible card in the chosen corner, using the measured panel heights and
available screen space. Defaults are four cards and 15 seconds. Stealth
suppresses incoming panels. Pause and stop clear the visible stack.

## Hotkeys

`HotkeyBinder` defines:

```swift
KeyboardShortcuts.Name.hideAll
KeyboardShortcuts.Name.acceptSuggestion
```

Default shortcuts:

```text
Control-Option-Command-H      hide all
Control-Option-Command-Return mark visible suggestion useful
```

Both shortcuts are configurable in **Settings → Shortcuts**. The
keyboard and menu handlers call `hideAll()` on the main actor. Each
hide clears the stack and cancels its subscription, including queued
cards. A fresh subscription starts immediately for a one-time hide
or when Stealth ends.

The `acceptSuggestion` identifier stores the user's shortcut for
**Mark suggestion useful**. The shortcut targets the top card. Its
handler and the Useful button check the panel's visibility before
recording feedback and dismissing that card. The primary button
handles opening a link.

## Dev launch hooks

`BootstrapScene` uses environment variables for QA and screenshots:

| Variable | Meaning |
| --- | --- |
| `TOCAIA_OPEN_WINDOWS` | Comma-separated windows to open. |
| `TOCAIA_SIMULATE_CARD` | Show the featured suggestion. |

These are dev-only surfaces and should not become product configuration.

The bootstrap window defaults to `.suppressed`. It uses `.presented`
for requested automation and pending onboarding in live mode.

## Package resolution

`Tocaia.xcworkspace/xcshareddata/swiftpm/Package.resolved` pins the
workspace dependencies used by Xcode and CI. Standalone SwiftPM builds
use `TocaiaCore/Package.resolved` and `TocaiaUI/Package.resolved`.
Keep all three in sync when updating dependencies.
