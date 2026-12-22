---
name: expert-collab
description: ReaHarvest expertise on the collab store (canonical model, journals, hybrid logical clock, merges, projection, PocketBase adapter) - questions, known traps, tests to require and blocking points. Loaded through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: collaboration

Read first: SPEC §6 in full (model, order of the writes, journals, not repeated here), §5.9 (what the store holds, and what it is never the source of), `packages/domain` (`CollabStore`, `Hlc`).

Written before the code, from SPEC.md: **review this skill after the first merged collab issue**, and drop what the code proved useless.

The property everything relies on: **the same set of operations gives the same state**, whatever their order, their number of deliveries and the computer.

## Questions

- Do two members who received the same operations in two orders see exactly the same thing?
- What does an older version of the application do with this operation: a new entity, a new field, a higher `v`? It must neither fail nor lose it.
- Is this data in the store, or in the node files? One source only (SPEC §5.9).
- What does the user see before the operation reaches the others, and if it never does?
- Would the port keep the same shape with PocketBase behind it?

## Traps

- The last line of a journal can be cut, by a crash or by a client still downloading: read up to the last line break, keep the offset there, and read the rest at the next poll. Cut in bytes, not in characters.
- A file shorter than its offset was replaced by the client: replay it from its start.
- An operation delivered twice, by a replay or an import: applying it again changes nothing.
- A late change to a deleted record, or a deletion older than a change: the order of SPEC §6.2 decides, never the order of arrival.
- The clock moves forward on receiving an operation too, not only on writing: otherwise an answer can sort before its question.
- Last writer wins **per field**: writing the whole record for one field erases the change of someone else.
- A tombstone removed too early brings the record back from an older journal.
- Rebuilding the projection replays everything: its cost grows with the years, not with the day.

## Tests to require

- The same operations shuffled, doubled and cut into batches at random, with a fixed seed: same final state.
- Ties at each level of the order.
- A journal cut at every byte of its last line, then completed.
- Incremental replay equal to a full replay.
- One contract suite for the port, run on each adapter; export then import gives the same content.

## Blocking in review

- A result that depends on the order of arrival, on the local time or on the order of a folder listing.
- An installation writing outside its own folder.
- A type of the journal or of PocketBase outside its adapter.
- A line of an existing journal changed or removed.
