# Guardrails

Rules hold only when something checks them. Three layers do: an automated
check in CI, the quarantine of the code to dismantle, and the skills that
frame every phase of the work.

## Architecture check

`dart run reaharvest_lints:check_architecture`, from the repository root.
It parses every Dart file of `packages/*/lib`, `apps/desktop/lib` and the
test folders with `package:analyzer`, and fails on:

| Check | Rule |
|---|---|
| `file-lines` | file over its budget ([rules.md](rules.md#budgets)) |
| `function-lines` | function or method over 50 lines; in test files, `main` and `group` closures are exempt and each `test` or `testWidgets` body is measured |
| `nesting` | block nesting over 4 inside a function |
| `mutable-fields` | class with more than 4 mutable fields |
| `layer-import` | import outside the table of [layers.md](layers.md): a package importing a package it may not, `dart:io` in `domain`, `rpp` or `ui/`, `reaharvest_index` in `ui/`, another package's `src/` |
| `adapter-construction` | `MountedFolderStorage(` outside `apps/desktop/lib/main.dart` and tests |
| `ui-*` | the checks marked **auto** in [ui.md](ui.md) |

Generated files (`lib/l10n/app_localizations*.dart`, `*.g.dart`) are
skipped. The check runs in the `analyze` job of CI, next to `dart format`
and `flutter analyze`, and in step 5 of `implement-issue`.

## Quarantine

The code written before these rules breaks them. It is not tolerated debt:
it is code to dismantle (README, "The existing code is not a model"). Its
violations are listed in `tool/architecture_quarantine.json`, one entry per
file, check and symbol, with its measured value and **the issue that
dismantles it**.

- A violation not in the quarantine fails the check.
- An entry without an open issue fails the check.
- A quarantined value that grows fails the check: nothing is added to code
  under demolition.
- A quarantined value that shrinks or disappears fails the check until the
  entry is lowered or removed in the same change.
- Adding an entry, or raising one, is refused by every review. There is no
  other exception mechanism: no `// ignore` for these checks.
- The quarantine is **empty before M1 closes**: the end-of-milestone audit
  refuses a milestone with entries left.

## Process

### Writing an issue

- One template for every issue: Context, Expected behavior, Acceptance
  criteria, Out of scope, Showcase UI components, **Design**.
- **Design** says: the modules changed or created (from
  [layers.md](layers.md)), the shared rules reused (from
  [shared-rules.md](shared-rules.md)), the files touched with their size, and
  how each budget stays met. A file that would exceed a budget names the
  split it needs first.
- A new issue is `needs-refinement`. Only `refine-issue` and the maintainer
  make it `ready`. An issue without a Design section is never `ready`.
- A chantier larger than one pull request is an umbrella issue with native
  sub-issues. Every real dependency is a native "blocked by" relation.
- Found work is a new issue or a comment on the open issue that will do it
  (AGENTS.md, "Where a decision lives"), never extra code in the current
  branch.

### Refining (`refine-issue`)

Reads the architecture folder, checks the code the issue will touch, and
writes the Design section from what it finds: never from guesses. A rule
the issue needs that already exists is named; a copy is never planned.

### Implementing (`implement-issue`)

- The plan restates the Design section, file by file.
- A file touched that is over a budget, or a rule about to be copied: stop,
  and propose the split or the reuse before any feature code.
- Verification adds the architecture check.

### Reviewing (`review-against-issue`, `issue-reviewer`)

Besides scope and criteria, the review gives a verdict on:

- the Design section followed;
- the architecture check passing, the quarantine not raised;
- no structure, pattern or helper copied from quarantined code;
- no rule duplicated (searched in the code and in
  [shared-rules.md](shared-rules.md));
- facts, plan, apply kept apart; no new shared mutable state;
- no work added to the UI isolate; no algorithm quadratic in the library;
- tests that prove each rule alone.

A breach of any of these is blocking.

### End of a milestone

Before the maintainer's hand validation, an architecture audit compares the
code with this folder: budgets, quarantine, shared rules, layers, and the
docs themselves. Its findings become issues of the next milestone, or update
this folder when the code is right and the folder is stale.
