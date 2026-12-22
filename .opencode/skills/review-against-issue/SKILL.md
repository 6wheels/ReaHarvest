---
name: review-against-issue
description: Review a diff against one ReaHarvest issue, point by point. Gives a verdict for each acceptance criterion and for the Design section, flags every change outside the scope or touching an out-of-scope item, and checks the AGENTS.md rules and docs/architecture/. Read-only; returns a report. Use before committing an issue's work, or when asked to check a branch against its issue.
---

# Review the diff against an issue

Arguments, from the request: the issue number, and optionally the base ref (default `origin/main`).

Read-only: change no file, write nothing to GitHub, commit nothing. Run only read commands: `gh issue view`, `git diff`, `git status`, `git merge-base`, `git log`.

## Steps

1. **Load the issue**: `gh issue view <n> --comments`. Extract:
   - the acceptance criteria (checkboxes);
   - the expected behavior;
   - the out-of-scope items;
   - the Design section;
   - the showcase components;
   - the coverage suites named in the Done section.

   Later text wins over older text.
2. **Load the diff**: `git diff <base>...HEAD`, plus the uncommitted changes (`git diff HEAD`) and the untracked files (`git status --short`). The default base is `origin/main`.
3. **Check each criterion** and give it one verdict:
   - `MET`: give the code that does it as `file:line`, and the test that proves it.
   - `PARTIAL`: say what is missing.
   - `NOT MET`.
   - `NOT VERIFIABLE`: say why, for example a hand check in REAPER.
4. **Check the scope**:
   - Map every hunk to the criterion it serves. A hunk with no criterion is `OUT OF SCOPE`.
   - A hunk that touches an out-of-scope item is a `VIOLATION`.
   - Test files are mapped to the criterion they test.
5. **Check the cross-cutting rules of `AGENTS.md`**:
   - pure Dart in `domain` and `rpp`;
   - adapters wired at the entry point only;
   - RPP targeted patches and atomic writes;
   - no blocking work on the UI isolate;
   - tokens only in UI code, and states shown as the issue specifies them;
   - new texts in both ARB files;
   - showcase updated for the listed components, with a golden test;
   - tests present for each criterion.
6. **Check the design** against the Design section and `docs/architecture/`, one verdict each (`OK` or `BREACH`, with `file:line`):
   - the Design section followed: modules, places, splits made first;
   - budgets: line count of each file and function touched; no quarantine entry added or raised in `tool/architecture_quarantine.json`;
   - one rule, one place: every rule the diff writes is searched in `docs/architecture/shared-rules.md` and in the code; a second copy is a breach;
   - facts, plan, apply kept apart; no new state shared between phases; dispatch on a sealed type in one place;
   - layers of `docs/architecture/layers.md` respected; nothing copied or extended from quarantined code;
   - no new work on the UI isolate; no cost growing with the product of two library-sized inputs;
   - each new rule tested alone, on in-memory values;
   - the track and the `expert-*` skills of the Design section against the diff (`docs/architecture/guardrails.md`): a missing skill, or a track too low, is a breach;
   - the size of the change and the benchmarks, as `docs/architecture/guardrails.md` ("Implementing") asks;
   - every decision of the issue's comments in its body or carried to its home by the diff (AGENTS.md, "Where a decision lives").
7. **Report**, in this form:
   - a table with one row per criterion: verdict and evidence;
   - a table with one row per design check: verdict and evidence;
   - the list of `OUT OF SCOPE` and `VIOLATION` hunks (`file:line`, one-line reason);
   - the rule findings;
   - **Verdict**: `PASS` only when every criterion is `MET` or justified `NOT VERIFIABLE`, every design check is `OK`, and there is no `VIOLATION` and no unexplained `OUT OF SCOPE`. Otherwise `FAIL`, with the shortest list of what blocks.

## Stop conditions

- The issue has no acceptance criteria, or no Design section: report "issue not refined: run refine-issue first" and stop.
- The diff is empty: report it and stop.
- Never fix, suggest code or rewrite the issue: report only.
