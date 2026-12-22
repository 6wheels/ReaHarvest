---
name: expert-testing
description: ReaHarvest expertise on tests (what proves a behavior, characterization, injected failures, fixtures, widget, golden and integration tests) - questions, known traps and blocking points. Loaded for every implementation and every code review, through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: tests

Read first: "Tests" in `docs/architecture/rules.md`, `test/fixtures/README.md` when a project file is involved.

Coverage says a line ran, not that it is right. The question for each test: **which wrong code would it catch?** Change the rule in your head (a condition reversed, a step skipped, an order swapped): if every test still passes, the behavior is not tested.

## Choose the lowest level that proves it

| To prove | Test |
|---|---|
| A rule, a plan, a merge | Pure function, in-memory values |
| Writes, order, failure, resume | `MemoryStorage` with injected failures |
| What only the real file system does (case, locks, dates, hidden) | A temporary folder, a few tests |
| A widget: actions, keyboard, states | Widget test |
| The look of a component | Golden, Windows only |
| A journey through the real layers | Integration test, only when the issue asks for one |

## Practice

- **Bug**: write the test first and see it fail for the reason of the bug. Say so in the report.
- **Refactor**: the behavior is frozen by tests before the first move, and those tests do not change with it.
- **Failure**: loop over every change (`failAt` from 1 to `changes`), not one chosen by hand.
- **Order or merge**: run the inputs in several orders, and twice.
- One behavior per test; its name says the behavior, not the function.

## Traps

- `MemoryStorage` is more tolerant than Windows (case, missing folders and files): a green test there does not prove the real storage (#345).
- An expected value computed with the code under test proves nothing: write it by hand.
- A golden updated to make the test pass hides the regression: look at the image, and say what changed and why.
- A fixed delay makes a flaky test: wait for the event, or drive the fake clock.
- Images and isolates run outside the fake clock of a widget test (`decodeImages`, `runAsync`).
- A mock that repeats the implementation breaks at each refactor: prefer the shared fakes.
- A fixture changed by hand is no longer a proof of what REAPER writes.

## Blocking in review

- An acceptance criterion with no test that would fail without its code, or no written reason.
- A test removed, skipped or weakened to pass.
- A failure path of the Design without its test.
- A coverage exclusion without a true reason.
