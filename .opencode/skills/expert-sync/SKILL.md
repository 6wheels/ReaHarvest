---
name: expert-sync
description: ReaHarvest expertise on the synchronization between the workspace and the repository (checkout, publish, release, base state, merges, conflicts) - questions, scenarios, known traps, tests to require and blocking points. Loaded through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: synchronization

Read first: SPEC §5.5 in full (the rules, not repeated here), §3.0 (cloud folders, where work happens), §7.1 (sync state), then the `expert-data-safety` skill: every one of its scenarios applies here, on two sides.

Written before the code, from SPEC.md: **review this skill after the first merged sync issue**, and drop what the code proved useless.

The application never sees the cloud, only a folder that a client fills and empties at its own pace. The other member is another computer, at another moment, perhaps with an older version of the application.

## Questions

- For each file: what are the base, the local and the remote contents, and which of the three can be missing? Go through every combination.
- What did the check rely on, and can the remote change before the write? What does it cost then?
- If it stops here, does starting again end well, with no question to the user?
- What does the other member see in the middle: a project without its media, a node file without its versions?
- Does the base describe what was really copied, or what was meant to be?

## Traps

- **Absent is not deleted.** A folder missing from the repository can be a drive not mounted, a client not signed in or a download not finished. A removal is decided on a positive proof (its `.trash/`, SPEC §5.5), never on an absence.
- A file written in the repository is not yet with the others: the client uploads later, in its own order. No message says "shared" as a certainty.
- Files arrive in any order, and partly: a set is complete when checked, not when its last file is there.
- The client can make a conflict copy instead of an error: it is a new file, found by the scan.
- Size and date are a hint to skip a hash, never a proof of equality for a conflict. A provider can change or round a date.
- A base updated before the copy ends turns an interruption into a silent loss at the next publish.
- An identity is a `versionId` or a `nodeId`, never a path: both sides rename.
- Hashing reads the file: on a streaming folder, it downloads it.

## Tests to require

- The decision as a pure function of (base, local, remote): one table with **every** combination, missing sides included.
- Each operation stopped at every change, then started again: same end as without the stop.
- Two workspaces on one repository, their actions interleaved.
- The merges: both sides changed, one side, none; the same merge twice changes nothing.
- The copy budget on large media, when the copy changes.

## Blocking in review

- A version of the repository overwritten without its hash checked against the base.
- A removal deduced from an absence.
- The base written before the content it describes.
- A decision taken in the middle of the copies instead of in the plan.
