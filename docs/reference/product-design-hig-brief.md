# Product and Design Brief - Meeting Assistant for macOS

This is the English translation and normalization of the broader HIG-oriented product/design source document.

## Purpose

This brief defines principles, flows, information hierarchy, states, and visual tone for mocks. It gives strong hints while leaving room for design creativity where the document marks choices as open.

## One sentence

A silent technical secretary that lives in the Mac menu bar, listens to the meeting, understands what is being discussed, and at the right moment slides in a discreet card with the link, note, or context the user needed.

## Design principles

1. Deference above all else.
2. Calm, not urgency.
3. Peripheral by default, central on demand.
4. Trust through transparency.
5. One key to disappear.
6. Native to the bone.

## Product surfaces

| Surface | Presence | When it appears |
| --- | --- | --- |
| Menu bar item | Always present, minimal | All the time |
| Suggestion card | Transient, peripheral | Relevant context |
| Control window | On demand | User opens it |
| Debug panel | On demand, optional | User inspects internals |
| Meeting review | On demand | After the meeting |

## Menu bar item

The item is always present and communicates capture state instantly. Clicking opens a compact popover with current state, start/pause, hide everything, control window, and recent suggestions.

States must include idle, listening, processing, suggestion available, and paused.

## Suggestion card

The card is the most important element. It is floating, transient, and peripheral.

It must be:

- glanceable;
- dismissible;
- non-focus-stealing;
- contextual;
- calm.

It carries source, title, reason, action, and dismiss. It should support entering, resting, hover/focus, optional expanded, exiting, and later stacked states.

## Control window

The control window should express:

- current session state;
- audio sources and live meters;
- capture route;
- live transcript with source separation;
- session suggestions;
- controls;
- initial meeting context.

It should feel like a compact native macOS utility, not a web dashboard.

## Debug panel

Debug is a first-class trust surface. It should show:

- real-time pipeline events;
- latency by step;
- permission state;
- active capture route and format;
- tool calls and results;
- why a card was or was not shown.

It may be denser and more technical than the rest of the UI, while remaining native.

## Meeting review

Meeting review is the searchable archive of what happened. It should show past meetings, full transcript, entities, links/cards shown, tool calls, summary, and search.

The tone is clean archive, not social feed.

## Onboarding and permissions

Onboarding must be honest and calm. It should explain why each sensitive permission is needed before prompting. It should never obscure what is captured and sent.

## Visual system

Use SF Pro, SF Mono where useful, SF Symbols, system grays and materials, one restrained accent, soft elevation, natural motion, Tahoe-consistent corners, first-class light/dark, VoiceOver, keyboard focus, and contrast support.

## Emotional states

The user should feel:

- listening: it is with me, silently;
- suggestion arriving: useful and right on time;
- no suggestion: silence is good;
- hide everything: gone instantly;
- reviewing afterward: organized and findable;
- debug: I understand what the machine did.

## Suggested mocks

The source brief requested mocks for menu bar states, popover, suggestion card, control window, debug panel, meeting review, onboarding, and light/dark variants.

The current checked-in mock set covers the first five product surfaces and is cataloged in [`../design/mocks.md`](../design/mocks.md).
