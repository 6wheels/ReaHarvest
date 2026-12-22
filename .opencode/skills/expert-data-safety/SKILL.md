---
name: expert-data-safety
description: ReaHarvest expertise on what writes, moves or removes the files of the user (storage, titles, fixes, migration, journal, undo, settings and library files) - questions, failure scenarios, known traps, tests to require and blocking points. Loaded through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: data safety

The files are the recordings of a band, often in a shared cloud folder: a loss may have no way back. Read first: "Persistence", "Paths" and "Errors" in `docs/architecture/rules.md`, SPEC §3.0 (cloud folders), §3.2 (reserved folders), §5.7 (REAPER running), §5.8 step 5 (journal, undo).

## Failure scenarios

The Design of a change that writes answers each line that applies, and a test proves the answer:

| Scenario | To answer |
|---|---|
| Stopped before, during and after each write, move or removal | What is on the disk, and what the next start does |
| Disk full, file locked, drive unmounted in the middle | What is undone, what is reported |
| Undo or retry itself interrupted | It can be resumed |
| Target already there, or differing only by case | Refused or free name, never overwritten |
| Source changed or gone since the plan was made | Detected before the first change |
| REAPER started between the check and the write | The window left, and what it can cost |
| The same operation run twice | Nothing changes the second time |

## Questions

- Which files does this touch that the user did not name? Who else uses them: another version, another project of the title, a plugin state?
- What cannot be read is unknown, not absent: does the code tell them apart?
- Is the date of each project kept (SPEC §4.2)?
- Does it read a file of a cloud folder only to look at its size or date?

## Traps

- REAPER locks nothing: writing an open project succeeds, and REAPER overwrites it at its next save (SPEC §5.7). Only the process check protects it.
- `IOSink.flush()` hands the bytes to the operating system, not to the disk: a rename can survive a power cut, and its content not (#330).
- A file is used by projects outside the current fix, or only named in a plugin state (SPEC §4.3; #96, #324).
- A free-name search that ignores its own folder renames it at every run: `v1 (2)`, then `v1 (3)` (#297).
- A folder named by local time goes back in time with daylight saving or another computer (#331).
- Windows compares names ignoring case, and refuses reserved device names (#319) and trailing dots or spaces.

## Tests to require

- The plan on in-memory facts; the application with a failure injected at **every** change (`MemoryStorage.failAt`, `failAfter`), then the undo.
- The fix, then its undo: the tree is back as it was, files, folders and dates.
- The fix twice: no operation the second time.

## Blocking in review

- A scenario of the table that applies and has no answer.
- A write, a move or a removal decided while applying, or not journaled where the journal exists.
- `delete` on what the user did not explicitly choose to purge.
- A read failure treated as "nothing there".
