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
  [shared-rules.md](shared-rules.md)), the files touched with their size (all
  lines, blank ones included, as the check counts them), and how each budget
  stays met. A file that would exceed a budget names the
  split it needs first.
- A new issue is `needs-refinement`. Only `refine-issue` and the maintainer
  make it `ready`, and only when it is **complete**: every section of the
  template filled ("None" where nothing applies), no **Open:** point in any
  of them, and a Design with its track, its expertise, its expected size and,
  on the critical track, its failure scenarios.
- A chantier larger than one pull request is an umbrella issue with native
  sub-issues. Every real dependency is a native "blocked by" relation.
- Found work is a new issue or a comment on the open issue that will do it
  (AGENTS.md, "Where a decision lives"), never extra code in the current
  branch.

### Decision levels

Every open point met by an agent has a level. In doubt between two levels,
the higher one (C over B, B over A).

| Level | What | Who decides |
|---|---|---|
| A | The answer follows from `SPEC.md`, `DECISIONS.md` or this folder | the agent, citing the source |
| B | A technical choice local to one module and easy to undo | the agent, on its recommendation, listed for the maintainer's veto |
| C | Behavior of the product, data safety, file format, shared rule, contract between packages, scope, dependency, stopgap, or anything that departs from `SPEC.md` or this folder | the maintainer, on the agent's recommendation |

A recommendation always comes with its reason and its source. No level
allows a budget exceeded, a rule copied or the quarantine raised.

### Tracks

The controls follow the risk. The refinement writes the track in the Design
section; in doubt, the higher one. A diff that turns out riskier than its
track moves up; none moves down during the implementation.

| Track | What | Critic | Plan | Code review |
|---|---|---|---|---|
| Light | Texts, theme values, a local fix or document without a design choice | none | compared with the Design by the orchestrator | Sonnet, low |
| Standard | Everything else | yes | compared with the Design by the orchestrator | Sonnet, medium |
| Critical | Writes, moves or removals of user files, on-disk formats, sync, RPP patches, updates and releases, quarantined code dismantled | yes, Opus | **validated by the maintainer** | Opus, medium |

- A plan **follows the Design** when it has the same modules, files, rules,
  dependencies and behavior, on code that did not change since. Anything else
  is a deviation, and goes to the maintainer, whatever the track.
- Every track keeps the same rules, tests, checks and independent review.
  The merge is always the maintainer's.

### Expertise

The rules of this folder hold for everyone. An `expert-*` skill adds, for one
domain, the questions to ask, the known traps, the tests to require and what
blocks a review. The role of an agent does not change with it: each one keeps
the view of the whole issue.

| Skill | Loaded when the change touches |
|---|---|
| `expert-ui` | `apps/desktop/lib/ui/`, `theme/`, `l10n/`, the showcase |
| `expert-app-state` | `apps/desktop/lib/state/`, `bootstrap/`, `main.dart` |
| `expert-data-safety` | `packages/library`; in `packages/repository`: storage, titles, fixes, migration |
| `expert-reaper` | `packages/rpp`, `packages/reaper`; in `packages/repository`: project files, plugin names |
| `expert-scan-index` | `packages/index`, `tool/perf/`; in `packages/repository`: the scan |
| `expert-sync` | `packages/sync` |
| `expert-collab` | `packages/collab`, the collab model of `packages/domain` |
| `expert-platform` | native runners, native dependencies, `.github/workflows/`, installer, updates |
| `expert-testing` | every implementation and every code review |

- The refinement writes the skills in the Design section; the implementer
  loads them; the critic and the reviewer work them out again from the draft
  or the diff, and report one that was missing.
- Load only those that apply: three at most, besides `expert-testing`. An
  issue that needs more is probably two issues.
- `domain`, the paths of `repository` and `lints` have none: this folder is
  enough.

**What enters an expert skill**: a line that changes what an agent does, has
a source (SPEC, a fixture, an issue, an official documentation), is written
nowhere else, and cannot be an automated check. 80 lines at most: a line
added to a full skill replaces a weaker one. A trap made impossible by the
code, a check or a test is removed. `audit-architecture` checks it.

### Refining (`refine-issue`, `orchestrate-refinement`)

Reads the architecture folder, checks the code the issue will touch, and
writes the Design section from what it finds: never from guesses. A rule
the issue needs that already exists is named; a copy is never planned.

- **The whole first.** The behavior is followed through every layer, with its
  callers, its readers and the open issues on the same modules. The fix goes
  to the root cause: a special case, or a guard repeated in several places,
  is a patch. A stopgap names the open issue that replaces it.
- **Refining and implementing are two phases.** Refining writes no code; the
  implementation starts on the maintainer's request, on a `ready` issue.
- **In a batch**, an independent critic tries to refute each draft, and the
  drafts are compared with each other: one cause, one rule, one contract,
  one owner. Only the orchestrator writes.

### Implementing (`implement-issue`)

- The plan restates the Design section, file by file.
- A file touched that is over a budget, or a rule about to be copied: stop,
  and propose the split or the reuse before any feature code.
- Verification adds the architecture check.
- **Size**: about 500 changed lines of `lib/` and `bin/` (generated files
  left out) is what a review reads well. A Design expected above it is split
  into issues, or says why it cannot be (a file moved as it is).
- **Performance**: a change of the scan, the index, a query, the copies of
  the synchronization or a library-sized view gives the figures of
  `docs/performance.md` before and after, in its pull request.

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

### Audits (`audit-architecture`)

After each batch of merged issues, an audit limited to what the batch changed
catches a drift while it is small: rules written twice, special cases piling
up, modules out of place. A blocking finding is handled before the next batch
on the same modules. The last commit audited is written in `progress/M<n>.md`.

Before the maintainer's hand validation of a milestone, a full audit compares
the code with this folder: budgets, quarantine, shared rules, layers, and the
docs themselves. Its findings become issues of the next milestone, or update
this folder when the code is right and the folder is stale.

### Learning

A bug, or a blocking finding of a review or an audit, asks one question: what
should have stopped it? The answer goes to the first of these that can hold
it, and only there:

1. an automated check or a type that makes it impossible;
2. a test;
3. a rule of this folder;
4. a trap in an expert skill.
