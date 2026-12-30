---
name: expert-app-state
description: ReaHarvest expertise on the state layer of the application (Riverpod services and views, tasks, library turns, startup and quit, isolates) - questions, known traps, tests to require and blocking points. Loaded through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: application state

Read first: "Riverpod" and "Concurrency" in `docs/architecture/rules.md`, "State and Riverpod" and "Async" in `docs/architecture/ui.md`, the app table of `docs/architecture/layers.md`, SPEC §5.2 (tasks, foreground).

## Questions

- What happens when the provider is disposed, the window closed or the library removed while this future runs?
- Which library turn does it run in? Which other action can start between its check and its write?
- Can every caller forget the check? A guard on data safety belongs in the operation, not in each widget.
- What does the user see while it waits, when it fails, when it is cancelled? Is the cancellation at a step that leaves a consistent state?
- After it ends, what is refreshed: one title, or the whole library?
- What crosses the isolate boundary, and is it only plain data?

## Traps

- A save or a callback queued runs after the provider is disposed and reads a dead `ref`: read what is needed before the wait, and end the queue before disposing and quitting (#270).
- A library turn is not re-entrant: a body that asks the turn of its own library waits for itself for ever (`LibraryTurns`).
- An error in the chain that starts the application skips everything after it, startup scan and interrupted fix included. Each startup step is tested as it is wired in `main.dart`, with the real types: `Future.timeout` on a `Future.wait` failed at run time only (#298).
- A closure given to `Isolate.run` captures its whole context: `this`, a `ref` or a notifier makes it fail, or copies far more than needed. Call a top-level or static function with values.
- Cancellation is cooperative (`TaskControl.checkCancelled`): between two steps, never in the middle of a write.
- Inside a listener, a provider derived from the one listened to may still hold its old value: compute from the value received (#405).
- The interface reads the index through a read-only connection; only background isolates write it (SPEC §7.1).

## Tests to require

- Dispose or quit while the work is pending: no error, and the write is on disk.
- Two actions on one library asked together: their order, and the second one when the first fails.
- Failure and cancellation of the operation: what is shown, what is refreshed.
- Providers tested with the ports overridden, never with a real folder where a fake is enough.

## Blocking in review

- A business rule in a provider or a service.
- Two package operations in a row in one service method.
- A write outside the turn of its library.
- File, parsing or library-sized work on the UI isolate.

Documentation: https://riverpod.dev, https://dart.dev/language/isolates
