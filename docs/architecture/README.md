# Architecture

How the code of ReaHarvest is built: its layers, the rules every change
follows, and the guardrails that check them. `SPEC.md` says what the product
does; this folder says how the code does it. Every agent reads it before it
plans a change (AGENTS.md): this file, `layers.md`, `rules.md`,
`shared-rules.md` and `guardrails.md` always; `ui.md` for a change in
`apps/desktop`; in `target.md`, the decisions, the refactor order and the
sections of the modules touched.

| File | Holds |
|---|---|
| [layers.md](layers.md) | Packages, layers, allowed dependencies, where new code goes |
| [rules.md](rules.md) | Design rules and size budgets |
| [ui.md](ui.md) | Rules and target structure of the Flutter layer |
| [shared-rules.md](shared-rules.md) | Registry: each business rule and its single home |
| [target.md](target.md) | Target structure of the core, decisions, refactor order |
| [guardrails.md](guardrails.md) | Automated checks, baseline, process of the skills |

## Principles

1. **One responsibility** per file, class and function. A file is read in one
   sitting; a function fits on a screen.
2. **Facts, then plan, then apply.** Reads gather facts; a pure function
   decides; one module applies the decision through a port. Decisions are
   never interleaved with I/O.
3. **No blackboard.** Phases exchange values (parameters, return values),
   never fields of a shared mutable object.
4. **One rule, one place.** A business rule is written once, registered in
   [shared-rules.md](shared-rules.md), and called everywhere else.
5. **Narrow, typed contracts.** A type has one role. No meaning hidden in a
   string; no data passed through a report.
6. **Layers point one way**: UI → state → packages → domain. Adapters are
   built in `main.dart` only.
7. **The UI isolate never waits** on a file, a parse, a hash or a query that
   grows with the library.
8. **KISS.** No abstraction without a second use or a port of the spec. Simple
   code that follows these rules beats clever code that does not.

## Budgets

| Measure | Limit |
|---|---|
| Lines of a `lib/` file | 400 |
| Lines of a test file | 800 |
| Lines of a function or method | 50 |
| Block nesting inside a function | 4 |
| Mutable fields of a class | 4 |

Details and how they are measured: [rules.md](rules.md#budgets) and
[guardrails.md](guardrails.md). A change that would push code over a budget
**splits first, then adds**: never the other way round.

## The existing code is not a model

This folder is the reference; the code is not. Where they disagree, the code
is wrong and is to be dismantled, never imitated:

- A file of the quarantine ([guardrails.md](guardrails.md#quarantine)) is
  code to dismantle. Its structure, its patterns and its helpers are never
  copied, extended or taken as an example, even when a new change is next to
  it.
- A change that needs code of the quarantine either works around it through
  its public functions, or is blocked by the issue that dismantles it.
- The target of each part is in [target.md](target.md); a new module is
  written to the target, not to the shape of its neighbours.

## No compatibility before the first release

Nothing is released yet: there is no user data to carry over. Until the
first release (M2, #31):

- File formats (`.node.json`, `.library.json`, `settings.json`, the
  migration journal, the index) change freely. A format change bumps its
  version, and a file of another version is refused with the existing
  messages; no migration code is written.
- Public APIs of the packages change freely: no deprecated alias, no
  forwarding `typedef`, no compatibility shim.
- Test libraries are built again from fresh copies.

From the first release on, formats evolve through versioned, tested
migrations (SPEC §7.1, §8).

## History

Third restructuring of the core (2026-12-21, code review of the end of M1).
The two before it fixed symptoms; this folder and its guardrails exist so
that the structure no longer drifts between restructurings.
