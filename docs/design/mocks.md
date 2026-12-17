# Mocks

Current visual mock catalog. These PNGs are reference states for the SwiftUI shell.

## Meetings window (live session view)

![Meetings window — live session](mocks/control-window.png)

Represents the active meeting cockpit: capture state, elapsed meeting context, microphone/system audio meters, live transcript, and model/language/latency chips.

Related implementation:

- `TocaiaUI/Sources/TocaiaUI/Meetings/`
- `TocaiaUI/Sources/TocaiaUI/Components/AudioMeter.swift`
- `TocaiaUI/Sources/TocaiaUI/Components/TranscriptView.swift`

## Debug panel

![Debug panel](mocks/debug-panel.png)

Represents live pipeline inspection: stage health, recent events, logs, and audio levels.

Related implementation:

- `TocaiaUI/Sources/TocaiaUI/Debug/`
- `TocaiaCore/Sources/TocaiaCore/Services/DebugTelemetryStore.swift`

## Suggestion card

![Suggestion card](mocks/suggestion-card.png)

Represents the floating contextual card: origin, title, reason, metadata, primary action, secondary action, and dismiss.

Related implementation:

- `TocaiaUI/Sources/TocaiaUI/Suggestion/SuggestionCardView.swift`
- `TocaiaUI/Sources/TocaiaUI/Suggestion/SuggestionPanel.swift`
- `TocaiaUI/Sources/TocaiaUI/Suggestion/SuggestionPanelController.swift`

## Menu bar popover

![Menu bar popover](mocks/menu-bar-popover.png)

Represents the menu bar home surface: listening state, pause control, recent suggestions, window shortcuts, and hide-all.

Related implementation:

- `TocaiaUI/Sources/TocaiaUI/MenuBar/`
- `TocaiaUI/Sources/TocaiaUI/Scenes/MenuBarScene.swift`

## Meeting review

![Meeting review](mocks/meeting-review.png)

Represents the memory surface: meeting list, search, summary, action items, links, and tabs for transcript/items/context.

Related implementation:

- `TocaiaUI/Sources/TocaiaUI/Meetings/`
- `TocaiaCore/Sources/TocaiaCore/Services/MeetingStore.swift`

## Mock asset naming

| File | Old file | Surface |
| --- | --- | --- |
| `mocks/control-window.png` | `mock-01.png` | Meetings window — live session |
| `mocks/debug-panel.png` | `mock-02.png` | Debug panel |
| `mocks/suggestion-card.png` | `mock-03.png` | Suggestion card |
| `mocks/menu-bar-popover.png` | `mock-04.png` | Menu bar popover |
| `mocks/meeting-review.png` | `mock-05.png` | Meeting review |

Future mocks should use descriptive names and be added to this catalog in the same change.
