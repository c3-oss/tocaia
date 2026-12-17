# Design docs

Design and surface documentation for Tocaia.

## Index

- [`product.md`](product.md) - product direction, principles, V1 boundary, visual system.
- [`surfaces.md`](surfaces.md) - menu bar, suggestion card, control, debug, meeting review, onboarding, settings.
- [`mocks.md`](mocks.md) - current PNG mock catalog.
- [`mock-prompts.md`](mock-prompts.md) - prompts for generating future mocks.

## Design philosophy

Tocaia should feel native because it is native. Prefer SwiftUI and system components over custom drawing. Use AppKit only where macOS behavior requires it: menu bar shell, panels, hotkeys, lifecycle, and permissions.

The core emotional tone is calm: the app is present, precise, and quiet.

## Current mock set

The current mocks cover:

- control window;
- debug panel;
- suggestion card;
- menu bar popover;
- meeting review.

See [`mocks.md`](mocks.md).
