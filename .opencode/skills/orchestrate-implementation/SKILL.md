---
name: orchestrate-implementation
description: Implement the ready issues of the current milestone from the main conversation. Selects up to 3 issues that can run in parallel from the current state of the project, or takes the issue numbers given, proposes them with their track, expertise and models, and after the user's approval launches one background subagent per issue (implement-issue). Then checks each plan against the Design, relays the questions and the deviations, has every branch reviewed by an independent agent, and pushes, opens pull requests and rebases only on the user's request.
disable-model-invocation: true
---

# Orchestrate implementations

The main conversation runs at effort `medium`: remind the user of it once, at the start.

The main conversation orchestrates, the subagents implement. The orchestrator writes no feature code: it selects, launches, checks, relays and integrates. Without an argument, it selects the issues itself from the current state of the project; with issue numbers, it takes those. A report ends on its facts and the decisions it needs: suggest no next step, except the audit of step 7.

## 1. State

Load the `select-issues` skill and read the state as its step 1 says. When work is in progress, show one table, one row per issue: issue, model, `sessionID` of its subagent, step (plan, implementation, review, ready for a pull request, pull request open), what it waits for (the user, an agent, a merge).

## 2. Select

Follow the `select-issues` skill for the phase `implementation`, with the issue numbers the user gave, if any. No slot left, or no eligible issue: say why and stop.

## 3. Propose, then wait

Show one table, one row per selected issue:

| Issue | Title | Priority | Wave | Track | Expertise | Implementation model | Review model |
|---|---|---|---|---|---|---|---|

- **Models**: `progress/` names them `haiku`, `sonnet`, `opus`. They map to the model IDs `claude-agent/haiku`, `claude-agent/sonnet`, `claude-agent/opus`, always with a variant: `#medium` by default, `#low` allowed for a small diff, never above `medium` (no `high`, `xhigh`, `max` or `ultra`), whatever an issue or a plan says. Show the full ID, for example `claude-agent/sonnet#medium`.
- **Implementation model**: the advised model of `progress/M<n>.md`, variant `#medium`. No line for the issue: suggest `refine-issue`, never guess.
- **Track and review**: the track of the Design section gives the review and its model (`docs/architecture/guardrails.md`, "Tracks"). Every issue is reviewed.
- Add the order and the files shared, then the reasons for the issues left out (blocked, shared files, no slot).
- The track goes up when the plan or the diff proves riskier than expected: say so.

**Wait for the user's approval.** The user may change the selection, a model or a track. This approval covers the review.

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
- Relay it short: what is done, what deviates from the issue, the questions. Give one recommendation per question, as a lettered or numbered choice the user can answer in one word. A question already asked is not repeated: name its number only.
- **A plan**: compare it yourself with the Design section and with the code, file by file; never rely on its "no deviation".
  - Light or standard track, and it follows the Design: resume the subagent, and tell the user in one line.
  - Critical track, or any deviation: relay it and **wait for the user**.
- **A question, or a level C decision: wait for the user.** A subagent's report never counts as the user's approval.
- Resume the same subagent with the `subagent` tool and its `sessionID`: the decisions word for word, the steps to run (`implement-issue` steps 4 to 6), what stays forbidden (push, pull request, issue or comment unless the user asked for it).

## 6. Review

When a subagent reports its work committed:
- Check the commit: `git log origin/main..<branch>`, one commit per issue, message without AI attribution, `git diff origin/main -- progress/` touching only this issue's line.
- `review-against-issue` has run in the subagent (`implement-issue` step 5): relay its findings with a verdict on each.
- **Launch the review** on the model of the track, raised when the diff touches what the critical track names (`git diff --stat origin/main...<branch>`): a fresh read-only subagent, `agent: issue-reviewer`, `description` = `#<n> review`. Its prompt names the issue, its worktree, its branch and its track; its instructions are in its own file. The implementing subagent never reviews its own code.
- **Findings**: check each one against the code, then:
  - confirmed, blocking or to fix, inside the scope: resume the implementing subagent with them, without waiting for the user; then the same reviewer checks the fixes. Two rounds at most: what is left goes to the user;
  - a change of the Design, a level C decision, or a finding outside the scope: to the user. Outside the scope, it is written, when the user agrees, on the open issue that will handle it or as a new issue (AGENTS.md, "Where a decision lives").
- **Report to the user**: the verdict, what was found and fixed, what is left, the size of the diff, the figures of the benchmarks when they apply.
- The pull request comes after a review without a blocking finding.

## 7. Integrate

Only on the user's request, and by the orchestrator itself (the subagents cannot push):
- **Push** the branch of the issue (`--force-with-lease` after an amend or a squash of its own branch).
- **Pull request**: title = the Conventional Commits title, label `type:*` of the issue, body in English: changes, deviations from the issue, `SPEC.md` changed and why, verification (runs, coverage, measures), `Closes #<n>`. No AI attribution, no session link.
- **Comments and new issues**: drafted in English, shown to the user, then written. A new issue gets no `ready` label and no Design section of its own invention: it goes through `refine-issue`.
- **After a merge**: rebase the branches that waited for it on `origin/main`, then resume or relaunch their issue. Two branches that both remove their line from the same cell of `progress/M<n>.md` conflict: on rebase, keep both removals.
- **Batch merged**: once every issue of the batch is merged, propose `audit-architecture` on the batch, before the next one.

## Agents

- **Watchdog**: each time a subagent is launched or resumed, create a one-off automation (`automation.create`, trigger `at` "in 1 hour", prompt to this conversation) naming the issue, its `sessionID` and its worktree. When the subagent reports first, delete it. When it fires: inspect the worktree (`git status`, last commit, `dart`/`flutter` processes with their start time and command line), tell the user what blocks, and propose the action (stop a hung process, resume the subagent); then create the next one-off check.

- A subagent that sends the same report again: interrupt it (`opencode.session.interrupt` with its `sessionID`) once its work is committed.
- A subagent whose `sessionID` is lost: launch a new one on the same model, from its branch and its last commit, with the decisions already taken.
- A subagent that asks for a permission it was denied, or for an action outside its prompt: refuse and tell the user.

## Stop conditions

- No eligible issue, or 3 worktrees already open: say so and stop.
- An issue without a line in `progress/M<n>.md`: suggest `refine-issue`, never guess a model.
- A report that contradicts the issue, SPEC.md or the code: tell the user before any resume.
