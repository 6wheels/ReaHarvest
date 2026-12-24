---
name: implement-issue
description: Implement one `ready` ReaHarvest issue. Without an argument, selects the eligible issue (open, `ready`, current milestone, every blocker closed) by priority and wave, and proposes it. Then writes a plan, validated by the user on the critical track or when it departs from the Design, implements only the acceptance criteria, runs format, analyze and tests, reviews the diff against the issue, and commits with a message that references the issue. Also run by `orchestrate-implementation` in a subagent.
disable-model-invocation: true
---

# Implement an issue

The argument is the issue number the user gives with the request (optional).

**In a subagent** (launched by `orchestrate-implementation`): the user does not see this conversation. Each "wait for the user" below means: end with your report and stop; you are resumed with the user's decisions. Report in French, once, and leave no background work running after it. Never push nor open a pull request: the orchestrator does it. Write to an issue only when your prompt says so.

## 1. Select the issue

Load the `select-issues` skill and follow it for the phase `implementation`:
- **Without an argument**: propose the first issue of its ranking, with its priority, wave, advised model and the reason for the choice, plus up to two alternatives. **Wait for the user's choice.**
- **With an argument**: check the eligibility of that issue. When it is not eligible, say why and stop.
- **In a subagent**: the eligibility is already checked; skip this step.

## 2. Prepare

- Read the issue with its comments, the SPEC.md sections it names, and its line in `progress/M<n>.md`. When the advised model differs from the current model, tell the user.
- Load the `expert-*` skills named by the Design section, and `expert-testing`.
- Read `docs/architecture/`, the files its `README.md` names. It is the reference: the existing code is not a model, and the code of the quarantine is never copied, extended or imitated.
- An issue that is not complete (`docs/architecture/guardrails.md`, "Writing an issue") is not ready: stop and suggest `refine-issue`.
- Count the running work: at most 3 agents at once. When 3 issues already have an open branch or worktree, stop and say so.
- Create a worktree and a branch from an up-to-date `main`: `git fetch origin && git worktree add ../ReaHarvest-worktrees/<n>-<slug> -b <n>-<slug> origin/main`. Work only inside it.

## 3. Plan

Present the plan:
- the Design section restated file by file: the module, its place in `docs/architecture/target.md`, its line count before and after, the functions changed with their size; the splits done first;
- the shared rules called, by their home; any rule the change creates, and whether a second module needs it (then it goes into `docs/architecture/shared-rules.md`);
- one entry per acceptance criterion, with the files to change and the test that proves it;
- the out-of-scope items, restated;
- the UI components to add or change, through the `add-ui-component` skill, even when their showcase part goes to another issue;
- the coverage suites to run;
- the **deviations** from the Design section, or "none": a module, file, rule, dependency or behavior it does not name, or code that changed since it was written.

**Then, by track** (`docs/architecture/guardrails.md`):
- **critical**, or any deviation: **wait for the user's validation.** A change to the plan is validated again;
- **light or standard, without deviation**: alone, show the plan and go on; in a subagent, return it and stop: the orchestrator compares it with the Design and resumes you.

A deviation met later, while coding: stop and ask, whatever the track.

## 4. Implement

- Write what the acceptance criteria and the Design section need, nothing more: no feature, no cleanup beyond them.
- **Split first, then add.** The splits named by the Design section are made first, with every suite green, before any line of the feature.
- When a file or function would exceed a budget, a rule would be written a second time, or quarantined code would grow, and the Design section does not cover it: stop and ask. Never add to such code "for now".
- Follow `AGENTS.md`: Rules, Architecture, UI, Performance, and `docs/architecture/rules.md`.
- Deferred or discovered work: ask the user, then write it on the open issue that will do it (`gh issue comment`), or draft a new `needs-refinement` issue; never only on this issue, whose comments end with it (AGENTS.md, "Where a decision lives").

## 5. Verify

- Run every check below in the foreground, never in the background, with an explicit shell timeout of 10 min (600000 ms), the longest the shell waits: a longer command moves to the background. On a timeout: stop the `dart`, `dartvm`, `flutter_tester` processes left in your worktree, run the check once again; a second timeout is reported with its output, never retried.
- `dart format .`, then `flutter analyze` with no issue.
- The architecture check of `docs/architecture/guardrails.md` passing, with the quarantine entries of the code dismantled removed and no entry added or raised.
- **Size**: count the changed lines of `lib/` and `bin/`, new files included. Above both the size accepted (Design or maintainer) and about 500: stop and report before any commit.
- The benchmarks, when `docs/architecture/guardrails.md` ("Performance") asks for them.
- `dart tool/coverage.dart <suite>` for every suite the issue names, plus the suites of every package changed. The `app` suite does not fit in one command. Delete `coverage/app-*.lcov`, then run one command each, one after the other (the batches share a generated file), stopping at the first failure:
  1. `dart tool/coverage.dart --no-gate widget`
  2. `dart tool/coverage.dart --no-gate --batch=<i>/3 integration`, for `<i>` = 1, 2, 3
  3. `dart tool/coverage.dart --gate-only app`: only this one checks the threshold.
- The integration test, when the issue asks for one, and its line ticked in the integration tests issue of the milestone.
- New texts in both ARB files.
- Run the `review-against-issue` skill on the diff. Fix the confirmed findings that are inside the scope; report the others to the user, with your verdict on each.
- In a subagent, do not review the quality of your own code: `orchestrate-implementation` has it reviewed by another agent after your commit, and resumes you with the findings to fix. Alone, have it reviewed the same way, as step 6 of `orchestrate-implementation` describes.

## 6. Commit

- **Planning line**, in the worktree of the issue, and only when the commit closes the issue (`Closes`):
  - Remove `#<n>` from `progress/M<n>.md`: the issue number from its wave or lane cell, or its row in a file without waves.
  - When a wave or lane is left with no issue, remove its row, and its model note if it named this issue.
  - Change nothing else. Run `git diff progress/` to check that only this issue's line changed.
  - The removal goes into the same commit as the code, so that it is merged with it.
  - With `Rel #<n>`, the file stays unchanged.
- Conventional Commits: `<type>(<scope>): <description>`, in English, imperative mood. The body references the issue (`Closes #<n>` when every criterion is met, `Rel #<n>` otherwise). No AI attribution and no session link.
- Show the message, then commit. Push or open a pull request only when the user asks. In a subagent, the message goes into your report.
- One commit per issue: squash the fixes and diagnosis commits of the branch before the pull request.
- A pull request, when asked: its title is the Conventional Commits title of the change, and it carries the `type:*` label of its issue (`gh pr create --label type:<kind>`): the release notes group the pull requests by this label.

## Stop conditions

- No eligible issue: say why (none `ready`, all blocked, milestone closed) and stop.
- An eligible issue has no line in `progress/M<n>.md` (no wave, no model): say so and suggest `refine-issue`. Never guess a wave or a model.
- At commit time, the issue's line is missing from `progress/M<n>.md`, or the diff of `progress/` touches another issue: stop and show it. Never fix another issue's line.
- An issue that is not `ready`, or that has an open blocker: stop. Never implement it, even when asked by number.
- A criterion that is ambiguous, contradicts SPEC.md or the code, or needs a decision: stop and ask (AGENTS.md, "When in doubt").
- The plan needs a validation it does not have: write no code.
- Analyze, tests or the coverage gate fail and cannot be fixed inside the scope: stop and report the output. Never lower a threshold, never skip a test, never add a coverage exclusion without a written reason.
- The review finds a criterion not met: do not commit with `Closes`.
- Before a commit with `Closes`: a decision of the issue's comments is neither in its body nor carried to its home by the diff (AGENTS.md, "Where a decision lives"): stop and ask where it goes.
- The architecture check fails, or would pass only by adding or raising a quarantine entry: stop and report. Never edit the quarantine upward.
