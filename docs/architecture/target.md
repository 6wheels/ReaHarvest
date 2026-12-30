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
               guarded_storage, undo, undo_check, migration_batch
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
lib/state/infra/     ports, tasks, foreground, library_turns, reaper,
                     window_behavior, logs
```

- Each service method: resolve the library, run one package operation in an
  isolate, log, ask for the rescan. Two operations in a row become one
  package function (`moveTitleAndRecordKnownValues`,
  `checkFinishOrganization`…).
- `finish` moves from `LibraryCatalog` to `MigrationActions`.
- `RepositoryStorage` comes from a provider overridden in `main.dart`.
- The interface, the theme, the kit and the showcase follow
  [ui.md](ui.md), with its target structure.

## Refactor order

Each step is one issue. It keeps the behaviour of the product unless it says
otherwise; code, APIs and file formats change freely (README, "No
compatibility before the first release"). It removes the quarantine entries
of the code it dismantles, and ends with every suite green. Steps 1 to 3
come before step 4: from then on, nothing new is built on the code to
dismantle. The safety fixes of step 3 are taken before the tests of step 2;
this is an order, not a dependency.
The quarantine is empty when the last step merges, before M1 closes.

Umbrella: #358. Core steps:

| Step | Content | Issues |
|---|---|---|
| 1 | Guardrails: architecture check, quarantine, CI | #359, #389 (before step 14) |
| 2 | Characterization tests: scan and plan dumps; the three duplicate rules pinned | #360, #386 |
| 3 | Safety fixes of M1, small and targeted | #328 to #332, #334, #385, #390 to #395, #397, #404 to #407, #410 |
| 4 | `repository` folders, trimmed barrel; `media.dart` and `media_plan.dart` split by file move only | #361 |
| 5 | `paths/`: helpers, naming, conventions, constants | #362 |
| 6 | `project/`: project facts, patches, plugin names | #363 (#342, #343, #402) |
| 7 | Scan pipeline, node files written at the end, one duplicate rule | #364 (#344) |
| 8 | Fix pipeline: scope, usage, planned tree, plan split, facts split | #365 (#342, #401) |
| 9 | Migration: typed journal, path remap, undo, batch | #366 (#342, #343) |
| 10 | Issues, reduced version (decision 3) | #367 |
| 11 | `index` split, storage factory, ranges | #368 (#339, #340, #341) |
| 12 | `domain` equality and contracts; versioned formats refused when unknown | #369 (#337) |
| 13 | `library` settings split | #370 |
| 14 | App state: services, views, infra; rules moved down | #371 (#347, #348, #349) |
| 15 | Tests split by module; `MemoryStorage` parity | #372 (#345) |
| M2 | Typed `Issue`, narrow queries, before the synchronization issues | #373 (#289) |

Interface steps ([ui.md](ui.md)):

| Step | Content | Issues |
|---|---|---|
| U1 | Safety net: goldens of every screen state, rebuild-count tests of list interactions, a benchmark per display mode and for To sort | #374 |
| U2 | Theme split into `tokens/` and `material/`, one source per value, lint exemption narrowed; pixel-identical | #375 |
| U3 | Showcase split into sections owning their state | #376 |
| U4 | Kit: dialogs, selection and hover, text metrics, status and outcome lights, menu chip, legend, wizard frames; components moved from `ui/common/` | #377 |
| U5 | Kit API and accessibility pass; kit layering | #378 (#350, #408) |
| U6 | Library screens: title views, capabilities, per-item selection, list and tree view models, routes; page, overview, filter bar, cards, list and tree split | #379 |
| U7 | Title detail split; version alerts and labels as views | #380 |
| U8 | To sort: view off the UI isolate, choices and selection notifiers, lazy proposals, measured heights, fix preview and report view | #381 (#288, #289) |
| U9 | Library setup: wizard and form notifiers, one file per step, editors apart from dialogs, shared field groups | #382 |
| U10 | Shell: app navigator, report-opening event, error hooks in `main.dart`, title bar through the window provider, recovery out of `ui/` | #383 (#348) |
