---
name: expert-scan-index
description: ReaHarvest expertise on the scan, its caches, the SQLite index, the search and the performance budgets - questions, known traps, tests to require and blocking points. Loaded through the expertise table of docs/architecture/guardrails.md.
disable-model-invocation: true
---

# Expertise: scan, index and performance

Read first: `docs/performance.md` (budgets, reference library), "Concurrency and performance" in `docs/architecture/rules.md`, the scan pipeline and `index` sections of `docs/architecture/target.md`, SPEC §7.1 (local data), §3.0 (on-demand files).

Reference size: 1,000 projects, 100 GB of media. A song can hold hundreds of media, and a plugin state several megabytes.

## Questions

- What is the cost in projects × media × versions? Write it down, with the numbers of the reference size.
- What makes the cached value wrong? Every such input is in its key: the file, its neighbours, the settings, the version of the rule.
- What does a rescan with no change read? It must open no file (B3).
- Which of the two wins when a full scan and the rescan of a title overlap?
- Can the figure be computed when its page opens, instead of being kept up to date?
- Is the slowness measured, and where? No optimization without a measure before and after.

## Traps

- A project rewritten by the application keeps its date, and maybe its size: the stamp alone says "unchanged". The scan reads again what the journal records as rewritten (SPEC §5.8 step 5).
- A full scan that started first and ends last overwrites the fresher rescan of a title (#341).
- A cached fact that depends on the files around the project goes stale when they change, not the project (#344).
- An isolate has a start cost and copies what it receives: one per file is slower than one per batch (#340).
- A function on a column (`substr`, `lower`) or a `LIKE` with a leading `%` does not use the index of the table; a prefix is a range.
- One statement per row outside a transaction waits for the disk each time.
- Holding whole files to compare or hash them: read by chunks (#343).

## Tests to require

- The number of files read and listed (`MemoryStorage.reads`, `listed`), not only the result.
- The incremental result equal to the result of a full scan, after each kind of change: added, removed, renamed, changed, moved.
- The cache invalidated by each input of its key.
- `dart tool/perf/bench.dart` before and after, when the scan, the index, a query or a library-sized view changes: figures in the pull request.

## Blocking in review

- A cost that grows with the product of two library-sized inputs.
- A content read or hashed when size and date did not change.
- A cache with an input missing from its key.
- A budget of `docs/performance.md` exceeded, or raised to pass.

Documentation: https://sqlite.org/queryplanner.html, https://sqlite.org/eqp.html
