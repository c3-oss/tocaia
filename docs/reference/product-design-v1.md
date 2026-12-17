# Tocaia - Product and Design Document (V1)

This is the English translation and normalization of the restrained V1 product/design source document.

## Discipline and platform

Discipline: native macOS product design and UI/UX, biased toward direct SwiftUI implementation.

Platform: macOS Tahoe, Apple Silicon, automatic light and dark modes.

Philosophy: restraint. V1 uses standard SwiftUI components, no custom rendering, no elaborate visual effects, and no decorative artifact that makes the app feel less native.

Purpose: foundation for mocks and implementation. Visible interface copy is English (`en-US`).

## What native and restrained means

A common mistake is thinking an app feels Apple because it has translucent glass, dramatic shadows, and animation. The best native apps are measured. They gain quality by using system components, semantic system typography, semantic colors, default spacing/corners, and motion only where it communicates state.

For Tocaia V1: if SwiftUI provides it, use it. Custom work is allowed only where there is no real alternative, essentially the floating suggestion card hosted in an AppKit panel.

## One sentence

Tocaia is a silent technical secretary that lives in the Mac menu bar. It waits quietly, listens to the meeting, understands the conversation, and shows a discreet card with the link or context the user needed at the right moment.

The name implies patient watchfulness. Every design decision should serve that personality.

## Principles

1. Deference: the interface serves the meeting and the work.
2. Calm: no shouting, no red badge, no sound, no abrupt motion.
3. Peripheral by default: normally a menu bar icon and a transient card.
4. Capture transparency: listening, recording, and sending state is visible.
5. One key to disappear: hide-all is sacred.
6. Default before custom: system component beats custom component.

## V1 scope

In V1:

- menu bar with capture state and essential controls;
- control window with active session, audio meters, live transcript, and suggestions;
- suggestion card with a minimal AppKit wrapper and SwiftUI content;
- permission onboarding;
- standard Settings scene.

After V1:

- richer meeting review;
- dedicated graph/timeline debug panel if needed;
- screen capture / vision;
- local STT.

The current app already includes separate debug and meeting review windows as visual shell surfaces. Treat them as implemented shell affordances, not proof that real debug/memory is complete.

## SwiftUI scene map

```text
@main App
├── MenuBarExtra("Tocaia")
├── Window("Tocaia", id: "control")
├── Settings
└── floating card: NSPanel + NSHostingView(CardView)
```

The app ships as a regular Dock app with a menu bar extra (`LSUIElement = NO`). The Dock icon is the launcher; the menu bar extra is the persistent reopen surface.

## Menu bar

Use a menu bar item as the app home. Required states:

- idle / not listening;
- listening;
- processing;
- suggestion available;
- paused.

The popover should show Tocaia name, status, pause/resume, hide everything with shortcut, recent suggestions, open control, and settings.

## Suggestion card

The card is the heart of the product. It must be glanceable, dismissible, and non-focus-stealing.

Anatomy:

- source label and SF Symbol;
- title;
- short context line;
- primary action;
- dismiss;
- system material background.

Policy:

- one card at a time in V1;
- throttle suggestions;
- suppress repeated suggestions;
- avoid confidence meters.

## Control window

The control window is the cockpit. It should show:

- session state;
- elapsed time;
- microphone and system audio meters;
- live transcript with `You` visually distinct;
- session suggestions;
- initial meeting context;
- start/pause, audio source, and hide-all controls.

## Debug

V1 debug should be simple and honest:

- permissions;
- active capture route;
- audio format;
- latency by stage;
- rolling event log;
- reason the last card was shown or suppressed.

Use monospaced text where it helps, without turning the panel into a raw terminal.

## Onboarding

Onboarding should explain why each permission is needed before triggering the system prompt. It should show permission state persistently and be explicit about cloud STT when used.

Suggested copy:

- `Tocaia listens so you do not have to take notes.`
- `To hear your meetings, Tocaia needs the microphone and system audio.`
- `Continue`
- `Not now`

## Settings

Use standard macOS Settings/Form. V1 settings:

- STT source;
- privacy note;
- suggestion card position;
- hide-all shortcut;
- launch at login;
- follow system appearance.

## Visual system

Use semantic system typography, semantic colors, system materials, default spacing/corners, default transitions, SF Symbols, and automatic light/dark support.

## Accessibility

Rely on native components, but add labels for icons/capture state and announce the floating card when it appears.
