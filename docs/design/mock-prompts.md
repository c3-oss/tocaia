# Mock prompts

Prompts for generating or iterating on visual mocks. Visible UI copy should be English (`en-US`).

## Control window

```text
Design a native macOS Tahoe SwiftUI control window for Tocaia, a silent meeting assistant that lives in the menu bar. The window is a calm utility cockpit, not a web dashboard. Show: listening state, meeting title, elapsed time, pause button, microphone and system audio meters, live transcript with "You" visually distinct from other speakers, and small chips for STT model, language, and latency. Use SF Symbols, system typography, semantic colors, and standard macOS materials. Keep the design restrained and implementable with standard SwiftUI components.
```

## Debug panel

```text
Design a native macOS debug panel for Tocaia. It is a first-class technical trust surface. Show pipeline stages for Audio, STT, Agent, Tools, and UI; recent events with latency; a monospaced rolling log; and microphone/system audio levels. It should be denser than the main app but still feel like a polished macOS inspector, not a terminal. Use SF Symbols, system controls, light/dark support, and restrained green status indicators.
```

## Suggestion card

```text
Design a floating non-modal suggestion card for Tocaia on macOS. It appears during a meeting when a relevant GitHub PR, Jira issue, note, or past meeting is mentioned. The card should be glanceable in half a second, dismissible, and calm. Include origin icon, source label, freshness, title, short reason, metadata badge, primary Open button, secondary icon button, and dismiss. Use system material, soft elevation, rounded corners, and no aggressive notification styling.
```

## Menu bar popover

```text
Design the menu bar popover for Tocaia, a menu-bar-first macOS meeting assistant. Show current capture state, meeting title, pause listening button, recent suggestions list, links to Control Window and Meeting Review, and a Hide Everything row with keyboard shortcut. Use native popover material, SF Symbols, system typography, and a narrow 300-380 pt layout.
```

## Meeting review

```text
Design a native macOS meeting review window for Tocaia. It should feel like a clean searchable archive. Show a left sidebar with meeting search and past meetings. Show the selected meeting with title, date, duration, tabs for Summary, Transcript, Items, Links, and Context. In Summary, show decisions, action items with checkboxes, and mentioned links. Use Notes/Mail-like clarity, SwiftUI-standard controls, and restrained spacing.
```

## Onboarding

```text
Design a short native macOS onboarding flow for Tocaia. It must earn trust before requesting permissions. Use one idea per screen, large SF Symbol, title, short paragraph, Continue and Not Now buttons. Cover microphone permission, system audio capture, and a clear cloud STT privacy explanation. Calm, honest, no dark patterns, standard SwiftUI components.
```
