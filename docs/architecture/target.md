# Target structure

Where the core goes, from the code review of 2026-12-21. Each section names
the module, its responsibility, and what moves into it. File sizes follow the
budgets of [rules.md](rules.md).

## Decisions of 2026-12-21

1. **Duplicated version ids**: the scanner's rule is the reference: per
   library and per root, conflict copies left out, a candidate sharing an id
   with a title reported as `knownVersionElsewhere`. One pure function; the
   index stores its result; the interface reads the stored issues.
2. **Node files** are planned by the scan and written at its end, before the
   index is updated. A scan that fails writes nothing. No change to SPEC.md
   (§3.2 and §3.3 say where, not when).
3. **Issues**: before the end of M1, the reduced version (candidate issues
   only on candidates; typed fields on `ScanCandidate` read by the fix
   proposals instead of issues; layout level stored as a key). At the start
   of M2, before the synchronization issues: a typed `Issue` separate from
   `Report`, and narrow index queries for the interface.

## `repository`

```
lib/src/
  paths/       library_path, conventions, naming
  storage/     mounted_folder_storage, json_lines, windows_hidden, content_hash
  project/     project_file, project_facts, project_patch, plugin_names
  titles/      node_file, scaffold, versions, titles, history, unsorted, adoption
  scan/        scanner, scan_result, scan_tree, layout_rules, node_plan,
               scan_titles, scan_candidates, copies, duplicates, known_values,
               checks/ (one file per rule family)
  fix/         fixes, fix_scope, fix_proposals, fix_facts, gather_fix,
               title_usage, leftovers, fix_preview, apply_plan,
               plan/ (operations, planned_tree, plan_fix, plan_versions,
                      plan_assets, plan_leftovers, plan_attach_file,
                      plan_report)
  migration/   migration, inventory, journal, journal_op, path_remap,
               guarded_storage, undo, migration_batch
```

### Scan pipeline

```
list (I/O) → ScanTree
→ node folders (layout_rules) → read node files (I/O)
→ titles + node plan (scan_titles, node_plan)
→ candidates (scan_candidates)
→ read projects, cached (I/O, project_facts) → copies
→ checks (each a pure function returning issues)
→ write planned node files (I/O) → assemble ScanResult
```

- `ScanTree`: index of the listing (folders, files, sizes by category,
  traces, children). Built once from the entries; immutable.
- `layout_rules`: which folder is a node, its level, the position issues
  against the known values, where a candidate is placed.
- `checks/`: folders, media and references, duplicates, known elsewhere,
  outside files, other files, leftovers, orphan nodes. Each takes explicit
  facts and returns its issues; each has its own tests.
- `scanner.dart` orchestrates only. `scanTitle` runs the same functions on
  one folder.
- The project cache is keyed by every input of the cached facts (#344).

### Fix pipeline

```
proposal → FixScope → gather_fix (I/O) → FixFacts
→ plan_fix (pure) → FixPlan (operations + report) → preview
→ batch: inventory → guarded apply → check → undo on failure
```

- `fix_scope`: the one `switch` on the fix kind; returns what is listed,
  read and cleaned, and whether the fix moves the folder or only media.
- `fix_facts`: `SourceFacts`, `TargetFacts`, `CleaningFacts`,
  `UnsortedFacts`, each used by the phases that need it.
- `plan/planned_tree`: the files as they will be once the planned operations
  are made (locate, move, copy, create, exists), case-insensitive. Shares
  `path_remap` with the journal.
- `plan/plan_versions`: organizing each version, split into folder choice,
  media placement, relocation, project normalization, id and node entries.
- `plan/plan_report`: the report of the plan, apart from the decisions.
- `media_plan.dart` and `media.dart` disappear: their names no longer match
  what they hold.

### Migration

- `journal_op`: sealed, typed journal operations, parsed once. `undo` and
  `inventory` read them; the JSON format stays in `journal.dart`.
- `migration_batch`: one function per fix (`applyOne`), the batch loop only
  sequences them.

## `index`

```
lib/src/  local_index (façade), schema, rows, scan_writer, scan_reader,
          catalog_queries, index_tasks, title_search, title_figures,
          library_statistics
```

- `LocalIndex` is a thin façade over these modules; transactions and
  snapshots stay in it. Its API is reshaped for its callers, with no
  compatibility kept.
- `index_tasks` receives a storage factory; it builds no adapter (#339).
- Duplicates are no longer computed in SQL: the writer stores the issues of
  the scan rule (decision 1).
- Prefix filters use ranges (#341).

## `domain`

- `Title`, `Version`, `Library`, `Layout`, `LayoutLevel`: `==`, `hashCode`,
  `copyWith`.
- `Version` keeps what the interface shows; the facts only the migration uses
  (`namedFiles`, references) stay in `repository`.
- `ReportItem.level` holds a level key; labels are resolved by the interface.
- M2: `Issue` (sealed payloads) for scan problems; `Report` for action
  outcomes.

## `library`

`settings.dart` split into `identity`, `library_entry`, `title_filter`
(with the matching rule moved down from the app), `preferences`,
`app_settings`, `settings_file`.

## App

```
lib/state/services/  library_catalog, library_scans, migration_actions,
                     version_actions, reaper_actions
lib/state/views/     titles, filters, to_sort, issues, title_files,
                     version_detail, statistics
lib/state/infra/     ports, tasks, library_turns, window_behavior, logs
```

- Each service method: resolve the library, run one package operation in an
  isolate, log, ask for the rescan. Two operations in a row become one
  package function (`moveTitleAndRecordKnownValues`,
  `checkFinishOrganization`…).
- `finish` moves from `LibraryCatalog` to `MigrationActions`.
- `RepositoryStorage` comes from a provider overridden in `main.dart`.
- `ui/` imports no `dart:io` and no `reaharvest_index`.
- `main_showcase.dart` split into one file per section under
  `lib/showcase/`.

## Refactor order

Each step is one issue. It keeps the behaviour of the product unless it says
otherwise; code, APIs and file formats change freely (README, "No
compatibility before the first release"). It removes the quarantine entries
of the code it dismantles, and ends with every suite green. Steps 1 and 2
come first: from then on, nothing new is built on the code to dismantle.
The quarantine is empty when the last step merges, before M1 closes.

| Step | Content | Existing issues |
|---|---|---|
| 1 | Guardrails: architecture check, quarantine, CI | — |
| 2 | Characterization tests: scan and plan dumps; the three duplicate rules pinned | — |
| 3 | Safety fixes of M1, small and targeted | #328 to #332 |
| 4 | `repository` folders, trimmed barrel; `media.dart` and `media_plan.dart` split by file move only | #355 |
| 5 | `paths/`: helpers, naming, conventions, constants | — |
| 6 | `project/`: project facts, patches, plugin names | #342, #343 |
| 7 | Scan pipeline, node files written at the end, one duplicate rule | #344 |
| 8 | Fix pipeline: scope, usage, planned tree, plan split, facts split | #342 |
| 9 | Migration: typed journal, path remap, undo, batch | #342, #343 |
| 10 | Issues, reduced version (decision 3) | — |
| 11 | `index` split, storage factory, ranges | #339, #340, #341 |
| 12 | `domain` equality and contracts; versioned formats refused when unknown | #337 |
| 13 | `library` settings split | — |
| 14 | App state: services, views, infra; rules moved down | #347, #348, #349 |
| 15 | Tests split by module; `MemoryStorage` parity | #345 |
| M2 | Typed `Issue`, narrow queries, before the synchronization issues | #289 |
