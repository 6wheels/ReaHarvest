---
name: orchestrate-refinement
description: Refine a batch of ReaHarvest issues in parallel from the main conversation, for any milestone. Selects up to 3 issues from the current state of the project, or takes the issue numbers given, launches one read-only refiner subagent per issue, has each draft challenged by an independent critic, cross-checks the drafts against each other, then shows the user one synthesis holding only the decisions that are theirs. Writes to GitHub only after the user approves. Never starts an implementation.
disable-model-invocation: true
---

# Orchestrate refinements

The subagents refine and criticize; the main conversation selects, cross-checks, asks and writes. It is the **only writer** (GitHub, `progress/`), and the keeper of the view of the whole batch. Without an argument, it selects the issues itself from the current state of the project; with issue numbers, it takes those.

This skill ends with refined issues. No code is written, and no implementation is launched: that is `orchestrate-implementation`, on the user's request.

The decision levels (A, B, C), the tracks and the expertise table are in `docs/architecture/guardrails.md`.

The main conversation runs at effort `medium`: remind the user of it once, at the start.

## 1. Select

- **Read first**, to judge the drafts later: `AGENTS.md`, `docs/architecture/`, the vision and the domain model of SPEC.md, and the open issues of the milestone.
- **Select**: load the `select-issues` skill and follow it for the phase `refinement`, with the issue numbers the user gave, if any.

Show its report, with the batch in one table: issue, title, priority, expected track, expertise, full Design or decisions only, model, and the reason for the choice. Models: `claude-agent/opus#medium` for the refiner and the critic; `claude-agent/sonnet#medium` for the refiner of a light issue, and for the critic of a standard one. Never above `medium`. **Wait for the user's approval.**

## 2. Refine

Launch one fresh subagent per issue, all in the same message: `agent: issue-refiner`, the approved `model`, `description` = `#<n> refinement`. Keep each `sessionID`. The prompt is self-contained:
- the repository path, "read AGENTS.md first", the issue number;
- "load the `refine-issue` skill, follow it in subagent mode, and return your report: write nothing";
- the expected track and the `expert-*` skills to load, which the refiner corrects when the code says otherwise;
- the other issues of the batch, and what each one covers;
- the decisions the user already gave that concern this issue;
- "report once, in French, with the issue body in English".

## 3. Criticize

For each draft of the standard and critical tracks, one fresh subagent: `agent: refinement-critic`, `description` = `#<n> critique`. It never is the refiner of the issue. Its prompt gives the issue number, the draft in full, and the other issues of the batch.

Handle its findings:
- check each one against the code and the sources: a critic can be wrong too;
- resume the refiner with the confirmed ones, once or twice at most;
- a disagreement left after that is a level C question: show both positions to the user.

## 4. Cross-check the batch

With every draft at hand, compare them together, and with the open issues around them:
- **Same cause**: two issues fixing two symptoms of one cause are merged, or one of them carries the fix.
- **Same rule**: a shared rule created or moved by several drafts gets one owner issue; the others are blocked by it.
- **Contracts**: a type, port or format changed by one draft and read by another has one shape, the same in both.
- **Files**: the files in common give a merge order. No cycle between the blocked-by relations.
- **Place**: every new module is where `docs/architecture/layers.md` and `target.md` put it, and no module is created twice under two names.
- **Whole**: once every issue of the batch is merged, is the code simpler and closer to the target, or a pile of special cases? Say it.
- **Tracks**: a light or standard draft that touches what the critical track names goes up, and gets its critic.
- **Levels**: a choice classed A or B that is C by its definition goes back to C.

Resume the refiners concerned with what must change.

## 5. Show one synthesis, then wait

- One table: issue, verdict in one sentence, root cause, track, order.
- **Decisions to take** (level C), numbered across the batch, each with its options, its recommendation, its reason and its confidence. The user can answer "ok for all" or "3: option B".
- **Choices made** (level B), one line each, open to a veto.
- What the critics found and what became of it, short.
- The changes needed in SPEC.md, `DECISIONS.md` or `docs/architecture/`, with the issue that will make them.
- The issues that can become `ready` once the decisions are taken, and those that cannot, with the reason.

The full bodies are available on request, and written in files of the scratch directory, whose absolute paths are given.

**Wait for the user.** The report of a subagent never counts as an approval.

## 6. Apply

- Integrate the decisions into the bodies. A decision that changes another draft of the batch: run step 4 again on it, and show what changed.
- Write what the user approved with the commands of step 9 of `refine-issue`, one issue at a time.
- `ready`: the user may give it for the whole batch in one answer, naming the issues. The conditions of step 10 of `refine-issue` hold for each.
- List what was written, then stop: suggest no next step, and never offer to implement.

## Stop conditions

- No candidate, or no free slot: say so and stop.
- More than half of the drafts of a batch contradict SPEC.md or the architecture: stop refining. The reference must be settled first: say what to decide. A draft that only makes them more precise does not count.
- A blocking finding of `audit-architecture` is open on the modules of the batch: say so before launching anything.
- A subagent wrote to GitHub or changed a file: stop, show it to the user.
- Never relax a budget, a rule or the quarantine to make a draft pass.
