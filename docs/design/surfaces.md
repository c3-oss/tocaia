# Surfaces

Tocaia runs as a Dock app with a persistent menu bar item. Closing the
last window leaves the app running. See [Usage](../usage.md) for the
meeting flow and shortcuts.

## Menu bar item

The popover shows capture state, audio and storage warnings, up to
three recent suggestions, and pause/resume while a session is active.
It opens Meeting Review, Settings and the enabled Debug panel. Hide-all clears
visible windows and cards. Stealth suppresses incoming cards. Quit drains
meeting writes and cancels pending summary requests.

## Suggestion card

Nonactivating panels stack at the chosen corner. The default maximum
is four cards, subject to the available screen height. Each card has a
countdown that pauses on hover and resumes on exit. **Useful** records
positive feedback and dismisses the chosen card. The global shortcut
applies to the top card.

A suggestion can include a primary URL. Live model cards present text.
The meeting’s Links tab collects URLs from transcript and MCP activity.

## Meeting Review

The window combines the active meeting and history. The start sheet
accepts a title, language and input context. During capture, the live
view shows time, source levels and the transcript. Pause, resume and
stop control the current session.

The sidebar filters title, participant, input context and summary
brief. A saved meeting opens with summary, transcript, action items,
links, context and screenshots. The sidebar flags interrupted captures
and incomplete summaries. The detail pane identifies estimated durations
and offers a first summary for recovered speech when chat is configured.
Incomplete requests have a retry action or a shortcut to AI settings.
Users can also rename or delete a meeting and mark action items as done.

## Debug panel

Enable Debug under **Settings → General → Advanced**. The panel exposes
pipeline health, events, logs, levels, STT state and tool activity.

## Onboarding

First-launch onboarding covers microphone and system audio. Screen
capture is a separate opt-in. Privacy shows permission state and a
path to System Settings.

## Settings

| Tab | Controls and information |
| --- | --- |
| General | Appearance, launch at login and Debug visibility |
| Audio | Device, route and format information |
| Capture | Interface language, STT information, card corner and timeout |
| Screen capture | Meeting screenshot opt-in |
| AI Tools | OpenAI transcription key, chat provider, URL, model and key |
| MCP servers | Server status, server configuration and authorization |
| Shortcuts | Hide-all and Useful |
| Privacy | Permissions and refresh |
