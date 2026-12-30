---
name: expert-ui
description: ReaHarvest expertise on the Flutter interface (screens, kit, theme, showcase, texts) - questions, known traps, tests to require and blocking points. Loaded through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: interface

Read first: `docs/architecture/ui.md` (the rules), SPEC §7.1 (visual direction), budgets B4 to B6 of `docs/performance.md`. A new or reworked component follows the `add-ui-component` skill.

## Questions

- What rebuilds on one hover, one keystroke, one selection, one scan event? Name the widgets.
- Who owns this state, and does it survive a rescan, a change of display mode, a dialog closed and opened again?
- Can the whole action be done with the keyboard? Where does the focus go when a dialog, a menu or a row closes or disappears?
- Which states exist: loading, empty, error, read only, disabled, long text? Are they all in the issue?
- Does it hold in French (longer), with the largest font size, in both themes and the three accents?
- Is the widget working around a value a view or a package should give? Then the fix is there.

## Traps

- A widget that opens or acts through a bare `GestureDetector` is out of the focus traversal: Tab skips it (#299).
- `ThemeData` built again has no value equality: `buildTheme` called in a `build` that runs often restarts the theme animation and rebuilds the whole tree at each tick (#229).
- A Material button wraps its content in an `AnimatedTheme`: rebuilt at each keystroke or frame, it restarts its animation each time. Keep the button out of what rebuilds (#231).
- One `State` owning a whole page: each `setState` lays out every section (#229).
- A lazy list with items of uneven heights estimates its extent: the scrollbar changes size and the position jumps. Heights are measured and kept by key (#234).
- `AbsorbPointer` blocks the pointer only, and from the next frame; a `HardwareKeyboard` handler escapes an early key handler. What must stop during a foreground task reads `foregroundPhaseProvider` (#405).
- Material comes from the `material_ui` package, not from `flutter/material.dart` (SPEC §7.1).

## Tests to require

- Keyboard and semantics of each interactive component: traversal, activation, Escape, disabled.
- Rebuild count for an interaction that touches a list.
- A golden per meaningful state, in both themes, made on Windows.
- The benchmark of the display mode concerned, when a list, its rows or its view model change.

## Blocking in review

- A rule, a sort, a filter or a permission decided in a widget.
- An interactive element out of reach of the keyboard.
- Work that grows with the library in `build`, or per keystroke, hover or selection.
- A pattern already in the kit written again in a screen.

Documentation: https://docs.flutter.dev/perf/best-practices, https://docs.flutter.dev/ui/interactivity/focus
