---
name: select-issues
description: Read the current state of ReaHarvest (milestones, issues, blockers, branches, pull requests, planning) and select the next issues to refine or to implement, with the reason for each choice. The single home of the selection rules, used by orchestrate-refinement, orchestrate-implementation and implement-issue. Use also when asked what to do next on the project. Read-only.
---

# Select issues

Arguments: the phase (`refinement` or `implementation`), and optionally issue numbers. Without a phase, do step 1 and recommend the phase to run next, with its batch.

Read-only: change no file, write nothing to GitHub, launch no agent.

## 1. State

Read it from `gh` and git, never from the markdown files:
- **Current milestone**: the lowest open milestone whose title starts with `M` (`gh api repos/{owner}/{repo}/milestones?state=open --jq '.[].title'`).
- **Issues**: `gh issue list --state open --limit 500 --milestone "<current>" --json number,title,labels`.
- **Blockers** of each candidate: `gh api repos/{owner}/{repo}/issues/<n>/dependencies/blocked_by --jq '.[] | "#\(.number) \(.state) \(.title)"'`.
- **What each candidate unblocks**, for the ranking: the same command with `dependencies/blocking`, open issues only.
- **Work in progress**: `gh pr list --state open --json number,headRefName,title,statusCheckRollup`, `git worktree list`, `git branch -a` (branches `<n>-*` of an open issue; the branch of a closed issue is a leftover, not work in progress), after `git fetch origin`.

Then the order and the advice, which only the files hold: `progress/M<n>.md` (waves, lanes, models, notes) and, during a restructuring, the order of `docs/architecture/target.md`.

A dependency written in those files or in an issue, without its native "blocked by" relation, counts as a blocker; report the missing relation. An order between steps is not a dependency: it only ranks.

**Slots**: 3 agents at once, of every kind (AGENTS.md). For an implementation, every issue with a worktree takes a slot, paused ones included.

## 2. Eligibility

**Never eligible**: a closed issue, an issue in progress, an umbrella (its sub-issues are), an issue reserved to the maintainer (hand validation, integration tests list).

| Phase | Eligible |
|---|---|
| Refinement, full | open, `needs-refinement`, no open blocker that will change its files |
| Refinement, decisions only | open, `needs-refinement`, with such a blocker: its Design waits for the merge |
| Implementation | open, `ready`, complete (`docs/architecture/guardrails.md`, "Writing an issue"), in the current milestone, every blocker closed, a line in `progress/M<n>.md` |

An issue not `ready` or not complete goes to `refine-issue`, with what it lacks: never propose to add the label here.

**Stale Design**: before an implementation, compare the files the Design names with `origin/main`. A file moved, removed, or whose line count is no longer the one written makes the Design stale: the issue goes back to `refine-issue` for its Design, and is not selected.

## 3. Rank

- **Refinement**: full before decisions only; then the order of the plan; then the issue that unblocks the most open issues, directly or through others; then `priority:high`, `medium`, `low`; then the lowest number. An issue the plan attaches to a step takes the place of that step, and is refined in the same batch as it when the slots allow. When the current milestone has nothing left to refine, take the next one, and say so.
- **Implementation**: `priority:high`, `medium`, `low`; then the order of the plan (the earliest wave or step; the issues of one step are equal); then the issue that unblocks the most; then the lowest number.

## 4. Compose the batch

Up to the free slots, in the order of the ranking:
- **Refinement**: prefer issues on the same modules: their design is decided together.
- **Implementation**: two issues run together only when neither blocks the other and they change no common file (their Design sections, the notes of `progress/`: "one at a time", "same files", "alone among the interface issues"), nor a file of an issue in progress. Nothing can run in parallel: propose the single best issue, and the order of the next ones.

A smaller batch is better than a forced one.

**Issue numbers given**: they replace the ranking, never the rules. Check the eligibility of each and the compatibility of the batch; for an issue refused, say why and what would make it eligible. Never add an issue the user did not name. More issues than slots: propose the split into batches.

## 5. Recommend the phase

Only without a phase:
- work waiting for the user or for a merge comes first: say what;
- commits of code on `origin/main` since the "Last audited commit" of `progress/M<n>.md` that close a batch of issues: `audit-architecture` from this commit;
- at least one eligible issue to implement: `orchestrate-implementation`;
- otherwise: `orchestrate-refinement`.

Both can run together within the slots: refine the next issues while the current ones are implemented. Refining far ahead produces stale Designs: with two full batches ready to implement, recommend implementing only.

## 6. Report

- The state in a few lines: milestone, issues in progress, ready to implement, left to refine, free slots.
- The batch, one row per issue: issue, title, priority, track, expertise, why now, full or decisions only for a refinement.
- The issues that came close and were left out, each with its reason.
- The gaps found: missing relation, missing planning line, stale Design.

The caller shows it to the user and waits for the approval.
