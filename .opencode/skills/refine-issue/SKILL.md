---
name: refine-issue
description: Refine one ReaHarvest GitHub issue before it can be implemented. Challenges it against SPEC.md, docs/architecture/, the other issues and the code, looks for the root cause rather than a patch, rewrites its body to the feature template with its Design section, gives a recommendation for every gap, and proposes blocked-by relations. Writes to GitHub only after the user approves. Adds the `ready` label only when the user explicitly says so. Also run by `orchestrate-refinement` in a subagent.
disable-model-invocation: true
---

# Refine an issue

The argument is the issue number the user gives with the request, written `<n>` below.

Goal: make the issue self-sufficient for an agent, sound for the whole project, with **nothing invented**. Every gap comes with a recommendation; none is filled silently. The decision levels (A, B, C) of `docs/architecture/guardrails.md` say who decides.

Refining never writes code. Implementation is another phase, started by the user on a `ready` issue.

**In a subagent** (launched by `orchestrate-refinement`): do steps 1 to 6, return the result of step 7 as your report, and stop. Write nothing: no GitHub, no file of the repository.

## Steps

1. **Read the issue and its sources** (read only):
   - `gh issue view <n> --json number,title,state,body,comments,labels,milestone` (`--comments` cannot be combined with `--json`; the comments come with the `comments` field). Later text wins over older text: comments, then "Implementation details", then "Rework".
   - Current blockers: `gh api repos/{owner}/{repo}/issues/<n>/dependencies/blocked_by --jq '.[] | "#\(.number) \(.state) \(.title)"'`.
   - `.github/ISSUE_TEMPLATE/feature.yml` (target sections).
   - The SPEC.md sections the issue names, and any other section its behavior touches.
   - `progress/M<n>.md` of its milestone: lane and advised model.
   - `DECISIONS.md`: open points that concern the issue.
   - Another issue is a source only while it is open: a closed issue, its body and its comments, is history (AGENTS.md, "Where a decision lives").
   - `docs/architecture/`, the files its `README.md` names: the layers, rules and budgets, the shared rules, the target of the modules the issue touches, the quarantine.
   - The code: search every file, symbol and behavior the issue names. Is it already done, in part or in full? Has it been renamed or removed?
   - The code the change will touch: each file with its line count, the functions it changes with theirs, and its entries in `tool/architecture_quarantine.json`. Search the code for every rule the change needs (`docs/architecture/shared-rules.md` first, then the code): does it exist already, once or several times?
   - The `expert-*` skills of the modules concerned (table of `docs/architecture/guardrails.md`), loaded by their name: answer their questions, and check their traps on this issue.
2. **Read the whole around it**, before judging any solution:
   - SPEC.md, the vision and the domain model: which part of the product does this serve?
   - The full path of the behavior through the layers, from the interface to the disk: every caller and every reader of the code concerned, not only the file the issue names.
   - The open issues of every milestone that touch the same modules, rules or data (`gh issue list --state open --limit 500 --json number,title,labels,milestone`, then the body of the related ones): the same cause, a planned rework, a later feature that needs the same contract.
3. **Challenge the issue**:
   - **Real**: confirm the problem in the code (`file:line`); for a bug, follow the failing path to its end.
   - **Cause, not symptom**: name the root cause. Search for the other places it shows. A fix that would have to be repeated elsewhere, adds a special case to a rule, or guards a caller against a wrong value it should never receive is a patch: propose the fix at the cause.
   - **Simplest**: is there a simpler solution that fixes the cause (KISS)? A future need is taken into account by not blocking it, never by building for it.
   - **Sound**: SPEC.md, `docs/architecture/`, and the established practices of Dart, Flutter and the platform.
   - **Complete**: failure cases, data safety, concurrency, performance on a library-sized input, tests.
   - **Right size, right time**: to split, merge, close, or do with another issue.

   Say so when the issue is sound: never invent an objection.

   A deliberate stopgap (data safety that cannot wait for the rework) is allowed only when it names the open issue that replaces it. It is a level C decision.
4. **List the gaps**, each with its evidence (SPEC section, `file:line`, issue or comment):
   - what the challenge of step 3 found;
   - contradictions with SPEC.md, with another issue or with the code;
   - criteria already met by the code, and stale names or references;
   - open questions, undecided options, vague or unverifiable criteria;
   - overlap with the scope of another issue;
   - design gaps: a file or function that would exceed a budget; a rule the change needs that exists already (to reuse) or exists several times (to unify first); quarantined code the change depends on, with or without an open issue dismantling it; a module the target of `docs/architecture/target.md` places elsewhere.

   Each gap is written in this form:
   - **Question**, with its evidence, and its **level** (A, B or C; in doubt, C).
   - **Options**: the realistic ones only, each with its cost and its risk.
   - **Recommendation**: one option and why, with its source: `file:line`, SPEC section, architecture rule, or a named practice with the link to its documentation.
   - **Confidence**: high, medium or low; when not high, what would settle it.

   Order of authority for a recommendation: SPEC.md and `docs/architecture/`, then the established practices, then the existing code, which proves facts and is never a model. A recommendation against SPEC.md or the architecture is allowed: it says so, names the text to change, and is level C.
5. **Draft the new body** in the sections of the feature template:
   - **Context**: why the change is needed, the root cause for a bug, with its SPEC sections.
   - **Expected behavior**.
   - **Acceptance criteria**: `- [ ]` checkboxes, one verifiable criterion each.
   - **Out of scope**.
   - **Showcase UI components**: the components to add or change in `apps/desktop/lib/main_showcase.dart`, or "None".
   - **Design**, from the code read in steps 1 and 2, never from guesses:
     - first line, `**Track**: <light, standard or critical>. **Expertise**: <the expert-* skills>.` (`docs/architecture/guardrails.md`);
     - its place in the whole: the callers and readers concerned, the open issues on the same modules, and what this change leaves to them;
     - the modules changed or created, each with its layer and its place in `docs/architecture/target.md`;
     - the shared rules reused, by their home in `docs/architecture/shared-rules.md`; a rule the change creates and a second module needs is added to that file by the change;
     - the files touched, each with its line count today and after the change, and the functions changed with theirs: every budget met;
     - the split done first when a file or function would exceed a budget;
     - the expected size of the change; above the size of `docs/architecture/guardrails.md`, the issues it is split into, or why it cannot be;
     - critical track: the failure scenarios that apply, each with its answer and its test;
     - the quarantined code involved: worked around through its public functions, or the issue that dismantles it as a blocker; never extended.
   - **Implementation details**: kept when the issue already had them, including the advised model from `progress/`.

   Rules:
   - Write only what the issue, its comments, SPEC.md and the decisions of level A and B say. Merge the "Rework" sections and every decision of the comments into the text, and drop what they replace.
   - A decision that must outlive the issue (AGENTS.md, "Where a decision lives") becomes an acceptance criterion: its home (`SPEC.md`, `docs/architecture/`, `DECISIONS.md`) updated by the change.
   - A level C gap is written as `**Open:** <the question>` until the user decides it.
   - **Open blocker that will change the files of this issue**: refine the decisions now, and leave the Design as `**Open:** written once #<blocker> is merged`. A Design written on code about to move is a guess.
   - Do not write any dependency in the body.
6. **Propose the relations and the planning line**:
   - **Blocked-by**: the open issues this one really needs merged first ("After #n", "Order", needed code), each with its reason. Lanes are not dependencies.
   - **Planning line** in `progress/M<n>.md` of the issue's milestone:
     - A lane file: the lane (an existing one, or a new one with its reason) and the advised model. The advised model goes in the model column of the lane, only when it differs from the default of that lane.
     - A file without lanes: one row, `#<n>` and its advised model.
     - A Backlog issue: no line.
     - The milestone changed: the line moves from the old file to the new one.
     - The line is already right: nothing to change.
7. **Show the user, and wait**, in this order:
   - the **verdict** in one or two sentences: sound as is, to reshape, to split, to merge or to close, and the root cause;
   - the level C questions, numbered, each with its recommendation, so that the user can answer "ok for all" or "2: option B";
   - the level B choices made, one line each, open to a veto;
   - the level A answers that change the issue, one line each with their source;
   - the diff of the body (old against new);
   - for a split: the title, labels and body of each new issue, every criterion of `<n>` kept in exactly one issue;
   - the proposed blocked-by relations, any label correction (type, area, priority), and the diff of `progress/M<n>.md`.
8. **Integrate the answers**: each decision goes into the body and its **Open:** point disappears. Show the parts that changed. A question left without an answer stays **Open:**, and goes into a comment with its recommendation.
9. **Apply only what the user approved**:
   - Body: `gh issue edit <n> --body-file <file>`.
   - Split: create the new issues first (`gh issue create`), `needs-refinement`, in the milestone and under the parent of `<n>`, with their Design left `**Open:** written by refine-issue`. `<n>` keeps the rest of the scope, or becomes their umbrella; it loses `ready` when its Design no longer holds. Then review the relations of `<n>`: each goes to the issue that now needs it.
   - Comment for the questions left open: `gh issue comment <n> --body-file <file>`.
   - Each relation: `gh api -X POST repos/{owner}/{repo}/issues/<n>/dependencies/blocked_by -F issue_id=$(gh api repos/{owner}/{repo}/issues/<blocker> --jq .id)`. Afterwards, list the blockers again to check the relation was created.
   - Planning line:
     - Edit only the line or lane cell of this issue, in a dedicated worktree (one for the whole batch). Keep the table format and the numeric order of the lane.
     - Show the diff, then commit. Push to `main` only when the user asks: an implementation starts from `origin/main` and needs this line.
10. **`ready` label**: only when the user explicitly says the issue is ready. Then run `gh issue edit <n> --add-label ready --remove-label needs-refinement`. Never suggest `ready` while a gap is still open, or while the issue is not complete (`docs/architecture/guardrails.md`, "Writing an issue").

## Stop conditions

- The issue is closed or missing: say so and stop.
- The user has not approved: nothing is written to GitHub.
- A level C gap: give the recommendation and wait. Never decide it. A gap without a recommendation is an incomplete refinement.
- A Design that needs a budget exceeded, a rule copied, or quarantined code extended: report it as a gap, with the split, the reuse or the blocker you recommend. Never write it as the design.
- Never edit SPEC.md, DECISIONS.md, `PROGRESS.md`, `docs/architecture/` or the code from this skill. When SPEC.md or the architecture needs a change, say so in the gap. In `progress/`, only the line of this issue may change. In `docs/architecture/target.md`, only the place of this issue in the refactor order may change.
- `progress/M<n>.md` already has uncommitted changes that this run did not make: show them and stop before writing it.
- The milestone has no `progress/M<n>.md` file: say so and stop before writing it. Creating a milestone file is the user's decision.
