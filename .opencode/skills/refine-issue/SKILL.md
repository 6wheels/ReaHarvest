---
name: refine-issue
description: Refine one ReaHarvest GitHub issue before it can be implemented. Reconciles it with SPEC.md, docs/architecture/, progress/ and the code, rewrites its body to the feature template with its Design section, reports every gap in a comment without filling it, and proposes blocked-by relations. Writes to GitHub only after the user approves. Adds the `ready` label only when the user explicitly says so.
disable-model-invocation: true
---

# Refine an issue

The argument is the issue number the user gives with the request, written `<n>` below.

Goal: make the issue self-sufficient for an agent, with **nothing invented**. Every gap is reported to the maintainer, never filled.

## Steps

1. **Read everything** (read only):
   - `gh issue view <n> --json number,title,state,body,comments,labels,milestone` (`--comments` cannot be combined with `--json`; the comments come with the `comments` field). Later text wins over older text: comments, then "Implementation details", then "Rework".
   - Current blockers: `gh api repos/{owner}/{repo}/issues/<n>/dependencies/blocked_by --jq '.[] | "#\(.number) \(.state) \(.title)"'`.
   - `.github/ISSUE_TEMPLATE/feature.yml` (target sections).
   - The SPEC.md sections the issue names, and any other section its behavior touches.
   - `progress/M<n>.md` of its milestone: lane and advised model.
   - `DECISIONS.md`: open points that concern the issue.
   - Another issue is a source only while it is open: a closed issue, its body and its comments, is history (AGENTS.md, "Where a decision lives").
   - `docs/architecture/`, every file: the layers, rules and budgets, the shared rules, the target of the modules the issue touches, the quarantine.
   - The code: search every file, symbol and behavior the issue names. Is it already done, in part or in full? Has it been renamed or removed?
   - The code the change will touch: each file with its line count, the functions it changes with theirs, and its entries in `tool/architecture_quarantine.json`. Search the code for every rule the change needs (`docs/architecture/shared-rules.md` first, then the code): does it exist already, once or several times?
2. **List the gaps**, each with its evidence (SPEC section, `file:line`, issue or comment):
   - contradictions with SPEC.md, with another issue or with the code;
   - criteria already met by the code, and stale names or references;
   - open questions, undecided options, vague or unverifiable criteria;
   - overlap with the scope of another issue;
   - design gaps: a file or function that would exceed a budget; a rule the change needs that exists already (to reuse) or exists several times (to unify first); quarantined code the change depends on, with or without an open issue dismantling it; a module the target of `docs/architecture/target.md` places elsewhere.
3. **Draft the new body** in the sections of the feature template:
   - **Context**: why the change is needed, with its SPEC sections.
   - **Expected behavior**.
   - **Acceptance criteria**: `- [ ]` checkboxes, one verifiable criterion each.
   - **Out of scope**.
   - **Showcase UI components**: the components to add or change in `apps/desktop/lib/main_showcase.dart`, or "None".
   - **Design**, from the code read in step 1, never from guesses:
     - the modules changed or created, each with its layer and its place in `docs/architecture/target.md`;
     - the shared rules reused, by their home in `docs/architecture/shared-rules.md`; a rule the change creates and a second module needs is added to that file by the change;
     - the files touched, each with its line count today and after the change, and the functions changed with theirs: every budget met;
     - the split done first when a file or function would exceed a budget;
     - the quarantined code involved: worked around through its public functions, or the issue that dismantles it as a blocker; never extended.
   - **Implementation details**: kept when the issue already had them, including the advised model from `progress/`.

   Rules:
   - Only reorganize what the issue, its comments and SPEC.md already say. Merge the "Rework" sections and every decision of the comments into the text, and drop what they replace.
   - A decision that must outlive the issue (AGENTS.md, "Where a decision lives") becomes an acceptance criterion: its home (`SPEC.md`, `docs/architecture/`, `DECISIONS.md`) updated by the change.
   - A point concerned by a gap is written as `**Open:** see the refinement comment` instead of being decided.
   - Do not write any dependency in the body.
4. **Propose blocked-by relations**: list the open issues this one really needs merged first ("After #n", "Order", needed code), each with its reason. Lanes are not dependencies.
5. **Propose the planning line** in `progress/M<n>.md` of the issue's milestone:
   - **Milestone M1 and later**:
     - A lane file: the lane (an existing one, or a new one with its reason) and the advised model. The advised model goes in the model column of the lane, only when it differs from the default of that lane.
     - A file without lanes: one row, `#<n>` and its advised model.
   - **Backlog issue**: no line.
   - **The milestone changed**: the line moves from the old file to the new one.
   - **The line is already right**: nothing to change.
6. **Show the user, and wait**:
   - the diff of the body (old against new);
   - the gaps comment, as it will be posted;
   - the proposed blocked-by relations;
   - any label correction (type, area, priority);
   - the diff of `progress/M<n>.md`.
7. **Apply only what the user approved**:
   - Body: `gh issue edit <n> --body-file <file>`.
   - Gaps comment: `gh issue comment <n> --body-file <file>`.
   - Each relation: `gh api -X POST repos/{owner}/{repo}/issues/<n>/dependencies/blocked_by -F issue_id=$(gh api repos/{owner}/{repo}/issues/<blocker> --jq .id)`. Afterwards, list the blockers again to check the relation was created.
   - Planning line:
     - Edit only the line or lane cell of this issue in the main working tree. Keep the table format and the numeric order of the lane.
     - Do not commit. Tell the user the file is changed and waiting for a commit.
8. **`ready` label**: only when the user explicitly says the issue is ready. Then run `gh issue edit <n> --add-label ready --remove-label needs-refinement`. Never suggest `ready` while a gap is still open, or while the Design section is missing or holds an **Open:** point.

## Stop conditions

- The issue is closed or missing: say so and stop.
- The user has not approved: nothing is written to GitHub.
- A gap needs a decision: report it and stop at the proposal. Never decide it.
- A Design that needs a budget exceeded, a rule copied, or quarantined code extended: report it as a gap and stop. Never write it as the design.
- Never edit SPEC.md, DECISIONS.md, `PROGRESS.md`, `docs/architecture/` or the code from this skill. When SPEC.md needs a change, say so in the gaps comment. In `progress/`, only the line of this issue may change.
- `progress/M<n>.md` already has uncommitted changes that this run did not make: show them and stop before writing it.
- The milestone has no `progress/M<n>.md` file: say so and stop before writing it. Creating a milestone file is the user's decision.
