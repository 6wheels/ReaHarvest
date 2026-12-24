# ReaHarvest

Collaborative REAPER project manager (Flutter desktop + Dart).

## Sources of truth

- **GitHub issues** define the scope and the acceptance criteria. Read the issue in full with its comments (`gh issue view <n> --comments`): a later section ("Rework", "Implementation details", comments) wins over older text.
- Only issues labelled `ready` may be implemented. Any other issue: do not start, ask.
- `SPEC.md` holds the vision, the domain model and the cross-cutting rules. Read the sections the issue names. Items marked **[TO VALIDATE]** are verified on real files or real REAPER behavior before the related feature is implemented; the outcome is recorded in `SPEC.md`.
- `PROGRESS.md` and `progress/` are for planning only (order, lanes, advised models), never a source of scope or state.
- Issue state (open, closed, labels, milestone) is read with `gh`, never from the markdown files.

### Where a decision lives

A comment on an issue holds only while the issue is open. A closed issue (its body and its comments) is history, never a source. Before an issue closes, each decision of its comments that must outlive it goes to its home:

| Decision | Home |
|---|---|
| What the issue does | its body |
| Behavior of the product | `SPEC.md` |
| How the code is built | `docs/architecture/` |
| Work deferred or discovered | the open issue that will do it, or a new `needs-refinement` issue |
| A dated choice with no other home (milestones, priorities, process, budgets) | `DECISIONS.md`, one line with the issue link |

## Workspace

Dart pub workspace (root `pubspec.yaml`). App in `apps/desktop` (Flutter, package `reaharvest`), libraries in `packages/<name>` (package `reaharvest_<name>`). New packages must be added to the root `workspace:` list and use `resolution: workspace`.

Commands (from repo root unless stated):
- `flutter pub get`: resolve the whole workspace
- `flutter analyze`: analyze everything
- `dart test` in a `packages/<name>` folder; `flutter test` in `apps/desktop`
- `dart tool/coverage.dart <suite>`: tests with the coverage gate
- `flutter run -d windows` / `flutter build windows` in `apps/desktop`

Test fixtures: real `.rpp` files in `test/fixtures/`.

## Rules

- Everything addressed to the maintainer (syntheses, questions, plans, reports) in French, even when the request is only a command or issue numbers. Everything written to GitHub or to the repository in English.
- In every message to the maintainer, the first mention of an issue gives its number and its title, or a short French version of it; in a table, the title has its place next to the number.
- Code, identifiers, comments and technical file names in English. UI text in English (default) and French, through ARB localization files.
- KISS. No speculative abstractions beyond the ports defined in the spec (`RepositoryStorage`, `CollabStore`).
- `packages/domain` and `packages/rpp` are pure Dart: no Flutter, no `dart:io`.
- Packages depend on interfaces from `domain`, never on concrete adapters. Adapters are wired only in the app entry point.
- No PocketBase or journal type leaks outside its adapter.
- RPP writer: targeted text patches only, never re-emit a whole file; atomic writes (temp file + rename).
- No destructive operation without trash/history and explicit confirmation.
- At most 3 agents at once, one worktree and one branch per issue.
- The main working tree stays on `main`, unchanged: every conversation shares it. Whoever changes a file of the repository, agent or main conversation, does it in a dedicated worktree and branch, removed once merged or pushed to `main`.
- Effort at most `medium`, for implementation and review (the model variant of every agent): never `high`, `xhigh`, `max` or `ultra`.
- Fixtures are saved by REAPER, never edited by hand, and hold no plugin storing a path (`test/fixtures/README.md`); a special file a test needs is built by the test.
- The tests of `packages/repository` share an in-memory `RepositoryStorage` with injected failures (`packages/repository/test/memory_storage.dart`): reuse it.
- Each milestone ends with a hand validation by the maintainer: not for an agent.

## Architecture

- `docs/architecture/` is the reference for how code is built: read it before planning any change (its `README.md` says which files). It wins over the existing code.
- The Design section of an issue names its track and its `expert-*` skills (`docs/architecture/guardrails.md`): load these skills by their name before planning, writing or reviewing.
- The existing code is not a model. Never copy, extend or imitate code of the quarantine (`docs/architecture/guardrails.md`); write new modules to `docs/architecture/target.md`.
- Budgets: 400 lines per `lib/` file, 800 per test file, 50 per function, nesting 4, 4 mutable fields per class. A change that would exceed one splits first, then adds.
- Facts, then plan, then apply: no decision interleaved with I/O, no state shared between phases.
- Fix the root cause, seen from the whole project, never a symptom: a special case, or a guard repeated in several places, is a patch. A stopgap needs the maintainer's agreement and an open issue that replaces it.
- One rule, one place: look in `docs/architecture/shared-rules.md` before writing a rule; never write a second copy.
- No compatibility before the first release: formats and APIs change freely, with no shim, alias or migration code.

## UI

- Look: DAW / mixing console, polished, never flashy. Own design system over a minimal Material base (SPEC §7.1).
- Every color, radius, spacing, text style and duration comes from the theme tokens (`apps/desktop/lib/theme/`): no hard-coded value. The native analyzer rule `no_hard_coded_style` (`packages/lints`) enforces it.
- Reuse the existing components (the kit: `apps/desktop/lib/ui/kit/`, one file per component, exported by `kit/kit.dart`) before writing a new one. The rule `no_raw_material_widget` forbids the Material widgets outside the kit, except the closed list of `buildTheme` (`lib/theme/app_theme.dart`). Where a rule has a justified exception, write `// ignore: reaharvest_lints/<rule>` with its reason on the line above.
- States are specified case by case, in the issue. Simple states stay on LEDs, with color and animation where possible. Keep it simple: no extra icon or shape unless the issue asks for it.
- The showcase (`apps/desktop/lib/main_showcase.dart`, real components on mock data, no I/O) must keep compiling; a new or reworked component is added to it. Run: `flutter run -d windows -t lib/main_showcase.dart` in `apps/desktop`.

## Definition of done

- The acceptance criteria of the issue are met, nothing beyond its scope. Deferred or discovered work goes to the open issue that will do it, or to a new issue ("Where a decision lives").
- Every decision of the issue's comments is in its body or carried to its home by the change ("Where a decision lives").
- The Design section of the issue followed; the architecture check passing (`docs/architecture/guardrails.md`), the quarantine not raised.
- `flutter analyze` clean; `dart tool/coverage.dart <suite>` passing for every suite the issue names (gate 95–100 %, each excluded line justified by `// coverage:ignore-…`).
- Every new text in both ARB files.
- `dart format .` before committing (the CI checks it).
- Pull request title in Conventional Commits: it becomes the merge commit title.
- The integration test of the feature written when the issue asks for it, and its line ticked in the integration tests issue of the milestone.
- `SPEC.md` changed only when the issue revealed a gap in it; the pull request says so.

## When in doubt

- Ask before acting, on any doubt: scope, wording, side effects, data safety. Never pick a default silently. Every question comes with a recommendation, its reason and its source.
- The decision levels of `docs/architecture/guardrails.md` say what an agent may decide and list (A, B), and what is always the maintainer's (C).
- An issue that contradicts `SPEC.md` or the code: stop and report the contradiction.
- When no one can be asked (unattended run): write the question as a comment on the issue and stop.

## Performance

Targets in SPEC §8; measurable budgets and benchmarks in `docs/performance.md`.
- Never block the UI isolate: scan, parsing, hashing, copies and index writes run in isolates.
- Cloud folders may contain on-demand files: never read or hash them unless size/mtime changed.
- Check the weight of a dependency before adding it (footprint, SPEC §8).
