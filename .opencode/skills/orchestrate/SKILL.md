---
name: orchestrate
description: Run the issues of the current milestone from the main conversation. Selects up to 3 ready issues that can run in parallel (across one or more waves), proposes them with the advised implementation model and the advised review (needed or not, model, variant), and after the user's approval launches one background subagent per issue (implement-issue). Then relays plans, questions and reports after checking them against the issue and the code, has the code reviewed on the model and variant the user confirmed, and pushes, opens pull requests and rebases only on the user's request.
disable-model-invocation: true
---

# Orchestrate issues

The main conversation orchestrates, the subagents implement. The orchestrator writes no feature code: it selects, launches, checks, relays and integrates. It takes no argument: it picks the issues itself.

## 1. State

Read the state from `gh` and git, never from the markdown files:
- open pull requests: `gh pr list --state open --json number,headRefName,title,statusCheckRollup`;
- branches and worktrees `<n>-*`: `git worktree list`, `git branch -a`;
- the waves, advised models and review notes of `progress/M<n>.md`.

When work is in progress, show one table, one row per issue: issue, model, `sessionID` of its subagent, step (plan, implementation, review, ready for a pull request, pull request open), what it waits for (the user, an agent, a merge).

## 2. Select

- **Candidates**: eligibility of step 1 of `implement-issue` (current milestone, open, `ready`, every blocker closed), from any wave: an issue of a later wave is a candidate as soon as its blockers are closed.
- **Slots**: 3 minus the issues that already have a worktree (paused ones included). No slot left: say so and stop.
- **Parallel**: two issues run together only when neither blocks the other, they change no common file (read each issue's files and the notes of `progress/M<n>.md`: "one at a time", "same files", "alone among the interface issues"), and neither changes a file of an issue in progress.
- **Pick** by priority (`priority:high`, `medium`, `low`), then the earliest wave, then the lowest number, up to the free slots.
- **Not parallel**: give the order (which one waits for the merge of which, and why). Nothing can run in parallel: say why (blockers, shared files, notes), and propose the single best issue.

## 3. Propose, then wait

Show one table, one row per selected issue:

| Issue | Title | Priority | Wave | Implementation model | Review | Review model |
|---|---|---|---|---|---|---|

- **Models**: `progress/` names them `haiku`, `sonnet`, `opus`. They map to the model IDs `claude-agent/haiku`, `claude-agent/sonnet`, `claude-agent/opus`, always with a variant: `#medium` by default, `#low` allowed for a small diff, never above `medium` (no `high`, `xhigh`, `max` or `ultra`), whatever an issue or a plan says. Show the full ID, for example `claude-agent/sonnet#medium`.
- **Implementation model**: the advised model of `progress/M<n>.md`, variant `#medium`. No line for the issue: suggest `refine-issue`, never guess.
- **Review needed**: yes by default. No when the diff is expected small and without logic (texts, theme values, a kit component already covered by goldens) and the issue is advised on Haiku: `review-against-issue` in the subagent is then enough. Always yes for a diff of `packages/`.
- **Review model**:
  - default: `sonnet#medium`;
  - `opus#medium` when the line of the issue says "reviewed by the largest model before merge", or the issue touches the RPP writer, a destructive operation, the sync or the index format, or dismantles quarantined code (a step of `docs/architecture/target.md`);
  - `#low` allowed for a small diff.
- Add the order and the files shared, then the reasons for the issues left out (blocked, shared files, no slot).
- These advices are refined later: after the plan (scope larger or smaller than expected), and after the commit (size and nature of the diff).

**Wait for the user's approval.** The user may change the selection, a model, the review or its variant.

## 4. Launch

- Once approved, launch every approved issue in the same message: one fresh subagent per issue, with the `subagent` tool: `agent: issue-implementer` (`.opencode/agents/`), `model` = the approved implementation model ID with its variant (for example `claude-agent/sonnet#medium`), `description` = `#<n> <short title>`. Keep the `sessionID` it returns: it is the only way to resume that subagent.
- The subagent does not see this conversation. Its prompt is self-contained:
  - the repository path, "read AGENTS.md first", the issue number, the eligibility already checked;
  - "load the `implement-issue` skill and follow steps 2 and 3, then stop and return the plan: write no code";
  - the other issues launched or in progress, their worktrees (not to be touched) and the files they change;
  - the facts and decisions the user already gave that concern this issue;
  - "when you claim the issue allows or requires something, quote it";
  - "report in French, once; leave no background work running after the report".

## 5. Relay

For each report of a subagent:
- **Check it before relaying**: the issue text (quote it), the code (`file:line`), the CI runs (`gh run view`). A subagent can misread the issue, or a review can flag a point that does not hold: say so.
- Relay it short: what is done, what deviates from the issue, the questions. Give one recommendation per question, as a lettered or numbered choice the user can answer in one word.
- With a plan, restate the approved review advice and say whether the plan changes it.
- **Wait for the user.** A subagent's report never counts as the user's approval.
- Resume the same subagent with the `subagent` tool and its `sessionID`: the decisions word for word, the steps to run (`implement-issue` steps 4 to 6), what stays forbidden (push, pull request, issue or comment unless the user asked for it).

## 6. Review

When a subagent reports its work committed:
- Check the commit: `git log origin/main..<branch>`, one commit per issue, message without AI attribution, `git diff origin/main -- progress/` touching only this issue's line.
- `review-against-issue` has run in the subagent (`implement-issue` step 5): relay its findings with a verdict on each.
- **Confirm the review**: show the diff size (`git diff --stat origin/main...<branch>`) and propose the review again (needed or not, model) with the rules of step 3, adjusted to the actual diff. **Wait for the user's confirmation** before launching it.
- The review runs in a fresh read-only subagent, with the `subagent` tool: `agent: issue-reviewer`, `model` as confirmed (variant at most `#medium`), `description` = `#<n> review`. Its prompt names the issue, the worktree of the issue and the branch. The implementing subagent never reviews its own code.
- **The reviewer**, from the worktree of the issue, with `origin/main...<branch>` as the diff:
  - checks first that the diff is the one of `git diff origin/main...<branch>`: an empty or different diff is reported, never reviewed;
  - runs the `review-against-issue` skill on the issue;
  - then reviews the quality of the diff: bugs and edge cases, error handling, data safety (destructive operations, atomic writes), concurrency and the UI isolate, the tests (do they prove the behavior, are failures covered), and the rules of `AGENTS.md`;
  - then reviews the design against `docs/architecture/`, read in full first: responsibilities (one per file, class and function), facts kept apart from plan and apply, no state shared between phases, one rule in one place (searched in the whole code, not only the diff), narrow typed contracts, layers, budgets, the cost of each new algorithm on a library-sized input, and nothing copied or extended from quarantined code; a design breach is blocking;
  - reports each finding with `file:line`, its severity (blocking, to fix, minor) and a one-line reason; no code, no fix.
- Relay the review findings with a verdict on each. Resume the implementing subagent with the findings the user wants fixed, inside the scope; the others are reported, or, when the user asks, written on the open issue that will handle them or as a new issue (AGENTS.md, "Where a decision lives").
- The pull request comes after the review, or after the user decided to skip it.

## 7. Integrate

Only on the user's request:
- **Push** the branch of the issue (`--force-with-lease` after an amend or a squash of its own branch).
- **Pull request**: title = the Conventional Commits title, label `type:*` of the issue, body in English: changes, deviations from the issue, `SPEC.md` changed and why, verification (runs, coverage, measures), `Closes #<n>`. No AI attribution, no session link.
- **Comments and new issues**: drafted in English, shown to the user, then written. A new issue gets no `ready` label and no Design section of its own invention: it goes through `refine-issue`.
- **After a merge**: rebase the branches that waited for it on `origin/main`, then resume or relaunch their issue. Two branches that both remove their line from the same cell of `progress/M<n>.md` conflict: on rebase, keep both removals. A freed slot: offer to run step 2 again.

## Agents

- **Watchdog**: each time a subagent is launched or resumed, create a one-off automation (`automation.create`, trigger `at` "in 1 hour", prompt to this conversation) naming the issue, its `sessionID` and its worktree. When the subagent reports first, delete it. When it fires: inspect the worktree (`git status`, last commit, `dart`/`flutter` processes with their start time and command line), tell the user what blocks, and propose the action (stop a hung process, resume the subagent); then create the next one-off check.

- A subagent that sends the same report again: interrupt it (`opencode.session.interrupt` with its `sessionID`) once its work is committed.
- A subagent whose `sessionID` is lost: launch a new one on the same model, from its branch and its last commit, with the decisions already taken.
- A subagent that asks for a permission it was denied, or for an action outside its prompt: refuse and tell the user.

## Stop conditions

- No eligible issue, or 3 worktrees already open: say so and stop.
- An issue without a line in `progress/M<n>.md`: suggest `refine-issue`, never guess a model.
- A report that contradicts the issue, SPEC.md or the code: tell the user before any resume.
