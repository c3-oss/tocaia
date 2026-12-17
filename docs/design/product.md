# Product and design direction

## One sentence

Tocaia is a silent technical secretary that lives in the Mac menu bar, listens to a meeting, understands what is being discussed, and surfaces the link, note, issue, or past decision the user needs at the right moment.

## Personality

Tocaia is a competent backstage assistant:

- present;
- precise;
- calm;
- technical;
- aware of when to stay quiet.

If a visual decision draws more attention than the meeting, it is wrong.

## Principles

1. **Deference.** The interface serves the meeting and the user's work, not itself.
2. **Calm.** No red urgency, no sound, no abrupt motion. Silence is a feature.
3. **Peripheral by default.** The normal state is a menu bar icon and occasional card.
4. **Central on demand.** Windows appear when the user asks to inspect or control.
5. **Transparent capture.** Listening, recording, sending, and degraded modes are visible.
6. **One key to disappear.** Hide-all is sacred and must never fail.
7. **Native to the bone.** SF Symbols, system typography, system colors, SwiftUI/AppKit where appropriate.
8. **Default before custom.** If SwiftUI provides the component, start there.

## V1 scope

The current app includes the menu bar item and popover, a Meeting Review
window for live sessions and history, suggestion cards, an opt-in
Debug panel, permission onboarding and Settings. See the
[surface guide](surfaces.md) for the controls on each screen.

V1 should not include:

- continuous screen vision;
- local heavy STT;
- write-capable integrations;
- autonomous agent behavior;
- complex custom rendering;
- promises that overlays are hidden from full-display capture.

## Visual system

Use system defaults unless a strong macOS behavior requires otherwise.

| Area | Direction |
| --- | --- |
| Typography | Semantic system text styles. SF Mono only for debug/logs/IDs. |
| Color | `.primary`, `.secondary`, `Color.accentColor`, semantic colors. |
| Materials | System materials for popovers/cards where appropriate. |
| Motion | Short, default, state-driven transitions. Respect Reduce Motion. |
| Iconography | SF Symbols, consistent weight and variants. |
| Layout | Native macOS utility density, not web dashboard density. |
| Light/dark | Automatic through semantic colors. Both should be first-class. |

## Accessibility

The app must support:

- VoiceOver labels for capture state and icons;
- keyboard focus across controls;
- Reduce Motion;
- Reduce Transparency;
- Increase Contrast;
- Dynamic Type where practical for macOS controls;
- visible focus rings.

Using system components does most of the work, but icons and transient cards still need explicit labels and announcements.

## Product invariants

- App is menu-bar-first while still running as a regular Dock app.
- Capture state is legible at a glance.
- The suggestion card is peripheral, glanceable, dismissible, and non-focus-stealing.
- Hide-all is always available.
- The user's speech is visually distinct from others in transcripts.
- Audio meters prove capture is working.
- Privacy and permissions are transparent.
- Debug explains the machine's decisions.

## Open design space

The following are intentionally open:

- exact menu bar symbol and state expression;
- card layout, size, and corner;
- arrangement of the visible card stack
- Meeting Review window composition
- debug density and visualization;
- meeting review layout;
- onboarding copy and SF Symbols;
- subtle delight that still respects calm.
