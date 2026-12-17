---
name: tocaia-ui-shell
description: SwiftUI and AppKit shell conventions for Tocaia. Use when changing AppState, scenes, menu bar behavior, windows, suggestion panel, hotkeys, settings, localization, or visible UI behavior.
---

# Tocaia UI Shell

Use this skill before changing SwiftUI scenes, AppKit lifecycle, menu bar
behavior, windows, settings, suggestion cards, hotkeys, or localization.

The conventions below operationalize `INTENT.md` § *Principles* (calm
> complete, native to the bone, transparent capture, one key to
disappear), the menu-bar / suggestion-card lines in § *What tocaia
is*, and the "not a residential note-taking app" line in § *What
tocaia is not*. A window that wants to live on screen, a card that
steals focus, or a hide-all that depends on network state is a
direction change.

## Layer boundary

`TocaiaUI` is presentation. It imports `TocaiaCore` and re-exports
`TocaiaCore` plus `KeyboardShortcuts` through `Exports.swift`.

Do not move Core Audio, persistence, networking, or provider DTOs into UI.
UI reads core behavior through protocols owned by `AppState`.

## AppState

`AppState` is `@MainActor @Observable` and is the root composition object.
Scenes receive it through `.environment(app)` and read it with
`@Environment(AppState.self)`.

Live services are default. Stubs are selected only by `TOCAIA_USE_STUBS=1`.

If UI needs new service data, prefer extending existing domain models or
protocols deliberately. Update docs with the protocol change.

## SwiftUI and AppKit split

SwiftUI owns normal views and scenes:

- menu bar popover;
- control window;
- debug panel;
- meeting review;
- settings;
- bootstrap helpers.

`AppDelegate` owns AppKit-only lifecycle:

- `SuggestionPanelController`;
- `HotkeyBinder`;
- async shutdown coordination.

Do not move panel, hotkey, or application lifecycle code into SwiftUI just to
avoid AppKit.

## Suggestion panel

The floating card is an `NSPanel` hosted through `SuggestionPanelController`.
It must not steal focus. `HideAllController` must dismiss it immediately.

Keep the card glanceable. Do not add persistent, complex workflows to the
floating card; use the control window or meeting review for deeper work.

## Hotkeys and windows

Current shortcuts:

- `Cmd-Shift-1` - control window.
- `Cmd-Shift-2` - debug panel.
- `Cmd-Shift-3` - meeting review.
- `Control-Option-Command-H` - global hide-all.

Changing a shortcut requires updating `README.md`, `docs/usage.md`,
`docs/design/surfaces.md`, and `AGENTS.md`.

## Localization

Packages use `defaultLocalization: "en"`. UI copy is English unless
localization is in scope. Reused app strings belong in
`Tocaia/Localizable.xcstrings`.

The active locale follows `ConfigFileStore.current.ui.language`; nil follows
the system locale.

## Validation

Focused checks:

```bash
just ui
just build
```

Manual checks for visible UI:

- launch without stealing focus;
- open each window from the menu bar and shortcuts;
- start, pause, resume, and stop a meeting;
- trigger hide-all while a card and windows are visible;
- inspect light and dark mode if the change affects colors or materials.

## See also

- `INTENT.md` § *Principles* (calm > complete, native to the bone, transparent capture, one key to disappear) and the menu-bar / suggestion-card lines in § *What tocaia is*.
- `docs/architecture/app-shell.md`
- `docs/design/surfaces.md`
- `TocaiaUI/Sources/TocaiaUI/AppState.swift`
- `Tocaia/AppDelegate.swift`
