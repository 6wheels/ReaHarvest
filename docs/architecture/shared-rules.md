# Shared rules

Each business rule used by more than one module, with its single home. Before
writing a rule, look for it here; after writing one that a second module
needs, add it here. A rule listed with copies is to be unified: no new copy
may be added.

Paths are relative to `packages/` unless they start with `apps/`. "Today"
names the copies found by the review of 2026-12-21: they are code to
dismantle, never to call from new code. New code calls the home, written
first if it does not exist yet. The column empties as the refactor goes.

## Scan and versions

| Rule | Home | Today (copies to remove) |
|---|---|---|
| Duplicated version ids (SPEC §4.2): per library **and** per root, conflict copies left out; the version a candidate shares with a title is `knownVersionElsewhere`, not a duplicate (decision of 2026-12-21) | `repository/scan/duplicates.dart` | `_Scanner._findDuplicates` (reference behaviour), SQL in `LocalIndex.updateTitle`, `duplicateVersions` in `domain/title.dart` used by `duplicatesProvider` |
| Conflict copies of projects and version folders (SPEC §3.0) | `repository/scan/copies.dart` | `_Scanner._findCopies` |
| Versions to adopt | `repository/scan/` result, read by the index | `ScanResult.toAdopt`, `toAdoptProvider` |
| Project facts: version id, media references, record path, render file and pattern, names in plugin states | `repository/project/project_facts.dart` | `_Scanner._readVersion`, `_readFacts` and the id reads of `media.dart`, `adoption.dart`, `history.dart` |
| Names a plugin state may hold (the set searched) | `repository/project/plugin_names.dart` | `_Scanner._namesUnder`, `mediaNames` in `media.dart` |
| Write the version id, record path, render file | `repository/project/project_patch.dart` | `_rewrite` in `media.dart`, `adoption.dart` |
| Leftovers of a title and what is kept | `repository/fix/leftovers.dart` (`titleLeftovers` + one `kept` predicate) | the `kept` predicate composed in the scanner and in the planner |
| Projects of a title not read | `repository/fix/title_usage.dart` | `media.dart`, twice in `media_plan.dart` |

## Paths and names

| Rule | Home | Today |
|---|---|---|
| Join, parent, prefix, "is within" | `repository/paths/library_path.dart` | hand-written `x.isEmpty ? '' : '$x/'` in `index`, `title_figures`, `library_statistics`, `navigation.dart`; `_inside` in `media_plan.dart` |
| Path from outside a module is safe: relative, no empty, `.` or `..` segment | `repository/paths/library_path.dart` | `_checkInLibrary` in `undo_check.dart` (`..` only), guard of `purgeTrash` in `versions.dart` |
| Where is this file after these moves | `repository/migration/path_remap.dart`, with an explicit case policy | `_Planner.locate`/`move`, `MigrationJournal.locate`/`origin`/`rewrittenAfter`, `fix_proposals.dart`, `undoFix` |
| Free name `name (n)` | `repository/paths/naming.dart` | four loops in `media_plan.dart`, `freePath` |
| Version folder name (`<label> - <member>`, then `(n)`) | `repository/paths/naming.dart` | `_Planner._free`, `_withOwner`, `_isFolderOf` |
| Reserved, excluded, set-aside and application folders; what the listing skips | `repository/paths/conventions.dart` | `_Scanner._add`, `prefillKnownValues`, four filters in `media.dart` and `media_plan.dart` |
| Application file names (`.library.json`, `Assets`, `Unsorted`…) | `repository/paths/conventions.dart` | private constants in `inventory.dart`, `scanner.dart`, `tool/clean_library.dart`; literals in `title_figures`, `library_statistics`, `version_actions.dart`, `assets_tab.dart` |

## Libraries and settings

| Rule | Home | Today |
|---|---|---|
| Root of a title (workspace or repository) | `LibraryEntry.rootOf`, one app helper `rootOfTitle` in `state/` | about 25 call sites, two of them in `ui/` |
| Folder overlap between libraries | `AppSettings.overlapping` | `library_catalog.dart` |
| Title filter matching, filter options | `library/title_filter.dart` | `apps/desktop/lib/state/navigation.dart` |
| Known values merge | `KnownValues` extension (`domain`) | `library_catalog.dart` |
| Whether repository fixes are allowed (`createdBy`, `ready`) | `Library` | `canFixRepository` in `navigation.dart` |
| Derived status of a title, status order | `Title.status`, the library's list once #47 lands | `navigation.dart`, `library_statistics.dart` |
| Latest version, tempo of a title | `Title` getters | `navigation.dart`, `library_statistics.dart` |

## Interface views

| Rule | Home | Today |
|---|---|---|
| When the popup of a foreground task shows | `apps/desktop/lib/state/infra/foreground.dart` | |
| Failure of an action: a cancellation is none, the rest goes to the notification zone | `apps/desktop/lib/ui/common/failures.dart` | `fail` in `version_ui_actions.dart`, `to_sort_list.dart`, `project_actions.dart`, `history_view.dart` |
| What the user may do on a title or a version (read only, free tree, collab ownership confirmation, move, keep only, fix) | `state/views/capabilities.dart`, from `Library` and `Title` rules | about 15 checks in `ui/library/`, `ui/title_detail/`, `ui/common/formats.dart` |
| Version label shown (label, else folder name, generic text) as fields per screen form | `state/views/version_label.dart` | `overview.dart`, `version_list_item.dart`, `version_pane.dart`, `statistics_view.dart` |
| Alerts of a version (missing plugins, duplicate, not adopted) | `state/views/version_alerts.dart` | `versionAlerts` in `ui/common/formats.dart` |
| Owner name of a version | `Library.memberName`, read through a view | `owners[id] ?? unknownOwner` in five widgets, `to_sort_list.dart`, `version_fields.dart` |
| Version name and folder validation, folder following the label | `repository/paths/naming.dart` | `versionNameError` (`formats.dart`), `folderForLabel` (`version_fields.dart`), `suggestedVersionName` (`new_version_dialog.dart`) |
| Assembling a fix from the user's choices, and its problems | `repository/fix/fix_proposals.dart` (`applyChoices`, `fixProblems`) | `_Choices` in `to_sort_list.dart`, `version_fields.dart` |
| Outcome level of a report or a plan (failed, blocked, warnings, done) | `Report` | `fix_dialog.dart`, `report_dialog.dart`, `tasks_zone.dart` |
| Member names valid; known value valid | `domain` | `members_editor.dart`, `known_values_editor.dart` |
| The layout has intermediate levels | `Layout.hasIntermediateLevels` | `organize_wizard.dart`, `library_form.dart`, `libraries_page.dart` |
| Tag equality (case-insensitive) | `library/title_filter.dart` | `filter_bar.dart`, `title_tags.dart`, `state/navigation.dart` |
| Display name save rule | the settings notifier | `first_run_wizard.dart`, `profile_page.dart` |

## Fixes

| Rule | Home | Today |
|---|---|---|
| What a fix kind lists, reads and cleans | `repository/fix/fix_scope.dart` (one `switch`) | 15 `is` checks in `media.dart`, `media_plan.dart`, `migration_batch.dart` |
| Proposal of the media fix of one version | `repository/fix/fix_proposals.dart` | `MigrationActions.versionMediaFix` |
| Read failure policy | `isReadFailure` | three policies in `_gatherProjects` |
