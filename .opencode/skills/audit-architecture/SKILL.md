---
name: audit-architecture
description: Audit the ReaHarvest code against docs/architecture/ after a batch of merged issues, before the hand validation of a milestone, or when asked. Runs the architecture check, reviews the quarantine, the shared rules, the layers and the docs themselves, and reports every gap with its evidence. Read-only; proposes issues and doc changes, writes them only after the user approves.
disable-model-invocation: true
---

# Audit the architecture

The argument, optional, is one of:
- a milestone (default: the current one, the lowest open milestone whose title starts with `M`): **full audit**;
- a base commit, or the issues or pull requests of a batch (default base: the "Last audited commit" of `progress/M<n>.md`): **batch audit**. Steps 3 to 5 are limited to the modules the batch changed, with their callers and readers; a copy of a rule is still searched in the whole code. The verdict says whether the next batch can start on these modules.

Every audit also looks at the changes together, not one by one: special cases added to the same rule, guards repeated in several callers, a stopgap whose replacing issue is closed or missing, two modules growing toward the same role. For a finding that a program could detect, propose the automated check with the fix.

Read-only until step 6: change no file, commit nothing, write nothing to GitHub.

## Steps

1. **Read** `AGENTS.md` and every file of `docs/architecture/`.
2. **Run the architecture check** (`docs/architecture/guardrails.md`) from an up-to-date `main`. Report its output as is.
3. **Quarantine** (`tool/architecture_quarantine.json`):
   - every entry with its issue: open or closed, milestone;
   - an entry whose issue is closed or missing is a gap;
   - for M1, and for any milestone the quarantine must be empty at: every entry left blocks the milestone.
4. **Code against the folder**, each finding with `file:line`:
   - **shared rules**: for each row of `shared-rules.md`, search the code for its home and for copies (same logic under another name, same SQL, same loop). A copy not listed is a gap; a listed copy whose issue is closed is a gap;
   - **new shared rules**: rules written in two places since the last audit (search the history of the milestone: `git log --since` on `packages/` and `apps/desktop/lib/state/`);
   - **layers**: imports and constructions against `layers.md`, beyond what the check covers (a rule in a service, a provider or a widget; I/O in a plan function; a read on the UI isolate);
   - **target**: modules placed against `target.md`;
   - **contracts and state**: a new type with several roles, a meaning hidden in a string, data read from a report, a field written by one phase and read by another.
5. **Docs against the code**: a statement of `docs/architecture/` the code proves wrong or stale (a module that moved, a rule superseded by a decision). Say for each whether the code or the doc is right; when unsure, ask.
   Also the `expert-*` skills of the modules audited, against "What enters an expert skill" of `guardrails.md`: a trap now impossible, a line repeated from elsewhere, a skill over its size, a lesson of the batch missing ("Learning").
6. **Report**, in French, in this form, then **wait for the user**:
   - the check output and the quarantine table;
   - the findings, grouped by kind, each with its evidence and severity (blocking for the milestone, to fix, minor);
   - the issues to create, drafted in English in the feature template, each `needs-refinement` with no Design section of its own (it goes through `refine-issue`);
   - the doc changes to make, as diffs;
   - **Verdict**: the milestone can go to hand validation, or the list of what blocks it.
7. **Apply only what the user approved**: create the issues (`gh issue create`), then the doc changes in a dedicated worktree, shown before any commit. Write the commit audited in `progress/M<n>.md`, on the line `Last audited commit: <short hash> (<date>)`, added when missing.

## Stop conditions

- The architecture check does not exist yet: say so, audit the rest by reading, and mark the verdict as partial.
- A finding that needs a decision (code or doc right): ask, never decide.
- Never fix code from this skill.
