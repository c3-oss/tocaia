# Tocaia UI Surface Change Prompt

Use this prompt when planning or reviewing a visible UI change: menu bar,
control window, debug panel, meeting review, settings, suggestion card,
onboarding, shortcuts, localization, or screenshots.

1. Read `INTENT.md` (especially § *Principles* — calm > complete,
   native to the bone, transparent capture, one key to disappear — and
   the menu-bar / suggestion-card lines in § *What tocaia is* and
   § *What tocaia is not*). Then read `AGENTS.md`,
   `.agents/skills/tocaia-ui-shell/SKILL.md`,
   `docs/architecture/app-shell.md`, and `docs/design/surfaces.md`.
2. Identify the affected surface:
   - menu bar;
   - suggestion card;
   - control window;
   - debug panel;
   - meeting review;
   - settings;
   - onboarding;
   - global shortcut.
3. Verify the SwiftUI/AppKit boundary:
   - normal views stay SwiftUI;
   - `SuggestionPanelController`, hotkeys, and app lifecycle stay AppKit-aware;
   - UI does not own Core Audio, persistence, networking, or provider DTOs.
4. Verify `AppState` remains the environment root and all UI updates stay on
   `@MainActor`.
5. For shortcuts or window behavior, update `README.md`, `docs/usage.md`,
   `docs/architecture/app-shell.md`, and `docs/design/surfaces.md`.
6. For visible copy, use English and update `Tocaia/Localizable.xcstrings`
   when the string is reused.
7. Run focused validation:

   ```bash
   just ui
   just build
   ```

Manual checks:

- launch without stealing focus;
- open every window from menu bar and shortcuts;
- start, pause, resume, and stop a meeting;
- trigger hide-all while windows and a card are visible;
- inspect dark and light appearance for visual changes.

Report:

- surfaces affected;
- accessibility and localization impact;
- docs updated;
- whether the change touches `INTENT.md` § *In scope (current)* or
  § *Out of scope, intentionally* (a residential window, a card that
  steals focus, or a hide-all that depends on network state all
  qualify);
- validation commands and results.

For deeper review, invoke `tocaia-ui-reviewer`.
