import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'background_inventory.dart';
import 'library_scans.dart';
import 'navigation.dart';
import 'providers.dart';
import 'report_paths.dart';
import 'tasks.dart';

final _log = Logger('library.catalog');

/// Why a folder cannot become a library.
enum LibraryProblem {
  /// The folder holds a cloud or collab library (milestone B).
  unsupportedMode,

  /// The folder is, contains or is inside a folder of another library.
  overlap,

  /// The folder holds an unreadable `.library.json`.
  invalidFile,

  /// The library already holds titles: its layout cannot change without a
  /// migration (SPEC §3.1).
  layoutLocked,
}

/// Why the organization of a collaboration folder cannot be finished.
enum FinishProblem {
  /// The member is not the creator of the library.
  notCreator,

  /// A fix is left to undo.
  fixToUndo,

  /// The inventory check of the latest migration shows a gap; the report
  /// of the gaps is in [FinishRefused.report].
  inventoryGap,

  /// The latest inventory is not complete: its completion was cancelled.
  inventoryIncomplete,
}

/// The end of the organization is refused ([FinishProblem]); nothing was
/// written.
final class FinishRefused implements Exception {
  const FinishRefused(this.problem, [this.report = const Report()]);

  final FinishProblem problem;
  final Report report;
}

/// Why the folders of a collaboration folder to organize are refused.
enum OrganizeProblem {
  /// The repository and the workspace are the same folder.
  sameFolder,

  /// One of them is inside the other.
  nested,

  /// One of them overlaps another library.
  overlap,

  /// The repository already holds a `.library.json`.
  alreadyLibrary,

  /// The repository holds an unreadable `.library.json`.
  invalidFile,
}

final class OrganizeException implements Exception {
  const OrganizeException(this.problem);

  final OrganizeProblem problem;

  @override
  String toString() => 'OrganizeException($problem)';
}

/// Writing the collaboration folder failed: [written] lists the files
/// written before, as absolute paths. No library was added.
final class OrganizeFailure implements Exception {
  const OrganizeFailure(this.written, this.cause);

  final List<String> written;
  final Object cause;

  @override
  String toString() => 'OrganizeFailure($cause, written: $written)';
}

final class LibraryException implements Exception {
  const LibraryException(this.problem);

  final LibraryProblem problem;

  @override
  String toString() => 'LibraryException($problem)';
}

/// The catalog of libraries: creation or attachment, removal, known values
/// and members (SPEC §3.1, §6.5).
class LibraryCatalog {
  LibraryCatalog(this.ref);

  final Ref ref;

  /// Library already described in [folder] (`.library.json`), or null.
  /// Throws [LibraryException] if the file is unreadable.
  Future<Library?> existing(String folder) async {
    try {
      return await readLibrary(MountedFolderStorage(folder));
    } on FormatException {
      throw const LibraryException(LibraryProblem.invalidFile);
    } on TypeError {
      throw const LibraryException(LibraryProblem.invalidFile);
    }
  }

  /// Whether [folder] holds a REAPER project (backups, history and trash
  /// left out), listed in an isolate. The layout of a library holding
  /// projects can no longer change (SPEC §3.1).
  Future<bool> hasProjects(String folder) => Isolate.run(() async {
    for (final e in await MountedFolderStorage(
      folder,
    ).list('', recursive: true)) {
      final segments = e.path.split('/');
      if (!e.isDirectory &&
          isProjectFile(segments.last) &&
          !segments.any(isExcludedFolder)) {
        return true;
      }
    }
    return false;
  });

  /// Known values to offer for [layout] in [folder] (SPEC §3.1).
  Future<List<KnownValue>> prefillKnownValues(String folder, Layout layout) =>
      prefillKnownValuesIn(folder, layout);

  /// Adds the local library at [folder] with [layout] (null: free tree):
  /// attaches the library already described there (keeping its id, and
  /// replacing its layout if it differs and is not locked), or creates it,
  /// with [knownValues] when given (SPEC §3.1). Then scans it. Throws
  /// [LibraryException].
  Future<void> addLocal({
    required String folder,
    required String displayName,
    required Layout? layout,
    List<KnownValue> knownValues = const [],
  }) async {
    final found = await existing(folder);
    if (found != null && found.mode != LibraryMode.local) {
      throw const LibraryException(LibraryProblem.unsupportedMode);
    }
    final changed = found == null || !sameLayout(found.layout, layout);
    if (found != null && changed && await hasProjects(folder)) {
      throw const LibraryException(LibraryProblem.layoutLocked);
    }
    final kept = changed
        ? Library(
            id: found?.id ?? LibraryId.generate(),
            mode: LibraryMode.local,
            layout: layout,
          )
        : found;
    final library = knownValues.isEmpty
        ? kept
        : kept.withKnownValues(knownValues);
    final entry = LibraryEntry(
      id: library.id,
      displayName: displayName.trim().isEmpty
          ? p.basename(folder)
          : displayName.trim(),
      workspaceRoot: folder,
    );
    final settings = ref.read(settingsProvider);
    final AppSettings updated;
    try {
      updated = settings.addLibrary(entry);
    } on ArgumentError {
      throw const LibraryException(LibraryProblem.overlap);
    }
    if (changed || knownValues.isNotEmpty) {
      await writeLibrary(MountedFolderStorage(folder), library);
    }
    await ref.read(settingsProvider.notifier).change((_) => updated);
    final knownText = knownValues.isEmpty
        ? ''
        : ', ${knownValues.paths.length} known values';
    _log.info(
      '${found == null ? 'Created' : 'Attached'} library '
      '${entry.displayName} at $folder'
      '${changed && found != null ? ', layout replaced' : ''}'
      '$knownText',
    );
    await ref.read(libraryScansProvider).scanTask(entry);
  }

  /// Why [repository] and [workspace] cannot be organized as a collab
  /// library (SPEC §5.8 step 1), or null. Reads nothing but `.library.json`.
  Future<OrganizeProblem?> checkOrganizeFolders(
    String repository,
    String? workspace,
  ) async {
    if (workspace != null) {
      if (p.equals(repository, workspace)) return OrganizeProblem.sameFolder;
      if (p.isWithin(repository, workspace) ||
          p.isWithin(workspace, repository)) {
        return OrganizeProblem.nested;
      }
    }
    if (ref.read(settingsProvider).overlapping([repository, ?workspace]) !=
        null) {
      return OrganizeProblem.overlap;
    }
    try {
      return await existing(repository) == null
          ? null
          : OrganizeProblem.alreadyLibrary;
    } on LibraryException {
      return OrganizeProblem.invalidFile;
    }
  }

  /// Organizes the folder [repository] in place as a `collab` library
  /// created by [creator], a member of [members] (SPEC §5.8 step 1). Writes
  /// the client folder of this installation, then `.library.json` (so that a
  /// failure before it leaves the folder organizable again), adds the
  /// library to the settings, and starts its full scan as a task. Nothing is
  /// written when the folders are refused ([OrganizeException]); a failed
  /// write throws [OrganizeFailure] and adds no library.
  Future<LibraryEntry> organize({
    required String displayName,
    required String repository,
    required String workspace,
    required Layout layout,
    required List<KnownValue> knownValues,
    required List<Member> members,
    required MemberId creator,
  }) async {
    final problem = await checkOrganizeFolders(repository, workspace);
    if (problem != null) throw OrganizeException(problem);
    final entry = LibraryEntry(
      id: LibraryId.generate(),
      displayName: displayName.trim(),
      workspaceRoot: workspace,
      repositoryRoot: repository,
    );
    final settings = ref.read(settingsProvider);
    final clientId = settings.clientId ?? newUlid();
    final library = Library(
      id: entry.id,
      mode: LibraryMode.collab,
      layout: layout,
      collab: CollabSettings(groupId: GroupId.generate(), createdBy: creator),
      members: members,
    ).withKnownValues(knownValues);
    final storage = MountedFolderStorage(repository);
    final written = <String>[];
    try {
      written.add(
        p.join(
          repository,
          await writeClientFile(
            storage,
            memberId: creator,
            clientId: clientId,
            computerName: Platform.localHostname,
            date: DateTime.now(),
          ),
        ),
      );
      await writeLibrary(storage, library);
      written.add(p.join(repository, libraryFileName));
      await ref
          .read(settingsProvider.notifier)
          .change(
            (s) =>
                s.addLibrary(entry).copyWith(clientId: s.clientId ?? clientId),
          );
    } on Object catch (error) {
      throw OrganizeFailure(written, error);
    }
    _log.info(
      'Organized collaboration folder ${entry.displayName} at $repository '
      '(workspace $workspace)',
    );
    unawaited(
      ref.read(libraryScansProvider).scanTask(entry, openReport: false),
    );
    ref.read(backgroundInventoriesProvider).start(entry);
    return entry;
  }

  /// Finishes the organization of the collab library [id] (SPEC §5.8 step
  /// 6), as a foreground task in the turn of the library: an incomplete
  /// latest inventory (the first one, taken in the background) is first
  /// completed, its background task stopped; refused ([FinishRefused])
  /// while a fix is left to undo, the inventory is still incomplete
  /// (cancelled) or its check shows a gap; otherwise writes `ready: true` in
  /// the `.library.json` of the repository, then rescans.
  Future<void> finish(LibraryId id) async {
    final entry = ref.libraryEntry(id);
    final root = entry.libraryRoot;
    await ref
        .read(tasksProvider.notifier)
        .run(
          (l10n) => l10n.taskFinishOrganization,
          (task) async {
            final library = await readLibrary(MountedFolderStorage(root));
            final me = ref.read(settingsProvider).identity.memberId;
            if (library == null || !canFixRepository(library, me)) {
              throw const FinishRefused(FinishProblem.notCreator);
            }
            // The first inventory, taken in the background, is completed in
            // the foreground before its check (SPEC §5.8 step 2).
            await ref.read(backgroundInventoriesProvider).stop(id);
            if (await unfinishedFixOn(root) != null) {
              throw const FinishRefused(FinishProblem.fixToUndo);
            }
            var report = await _checkInventoryIsolated(root);
            if (report == null) {
              task.step((l10n) => l10n.taskStepInventory);
              final complete = await takeInventoryOn(
                root,
                hasherOf: xxh3Hasher,
                reporter: MigrationTaskReporter(task, entry.displayName),
              );
              if (complete) report = await _checkInventoryIsolated(root);
            }
            if (report == null) {
              throw const FinishRefused(FinishProblem.inventoryIncomplete);
            }
            if (!report.isEmpty) {
              throw FinishRefused(
                FinishProblem.inventoryGap,
                rootedReport(root, report),
              );
            }
            await finishOrganization(MountedFolderStorage(root));
            _log.info('Organization of ${entry.displayName} finished');
            task.step((l10n) => l10n.taskStepScan);
            await ref.read(libraryScansProvider).scan(entry);
          },
          foreground: true,
          quiet: true,
          library: id,
        );
  }

  /// Known values of the library [entry], and those still used by a folder
  /// in any of its roots (paths joined with `/`), which cannot be removed
  /// (SPEC §3.1).
  Future<({List<KnownValue> values, Set<String> used})> knownValuesOf(
    LibraryEntry entry,
  ) async {
    final library = await readLibrary(MountedFolderStorage(entry.libraryRoot));
    final values = library?.knownValues ?? const <KnownValue>[];
    final used = <String>{};
    for (final path in values.paths) {
      for (final root in entry.roots) {
        if (await Directory(p.joinAll([root, ...path])).exists()) {
          used.add(path.join('/'));
          break;
        }
      }
    }
    return (values: values, used: used);
  }

  /// Replaces the known values of the library [entry] (SPEC §3.1), in the
  /// turn of the library. [read] is the list the editor opened with: the
  /// values added to the file since (by a batch), which [read] did not
  /// know, are kept. A value of [read] absent from [values] stays removed.
  /// Then rescans it, as a task whose report is shown at the end.
  Future<void> setKnownValues(
    LibraryEntry entry,
    List<KnownValue> values, {
    required List<KnownValue> read,
  }) async {
    final merged = await ref.read(libraryTurnsProvider).run(entry.id, () async {
      final storage = MountedFolderStorage(entry.libraryRoot);
      final library = await readLibrary(storage);
      if (library == null) return null;
      var result = values;
      for (final path in library.knownValues.paths) {
        if (!read.knows(path)) result = result.withPath(path);
      }
      await writeLibrary(storage, library.withKnownValues(result));
      return result;
    });
    if (merged == null) return;
    _log.info(
      'Known values of ${entry.displayName} set: '
      '${merged.paths.map((v) => v.join('/')).join(', ')}',
    );
    await ref.read(libraryScansProvider).scanTask(entry);
  }

  /// Declared members of the library [entry] (SPEC §6.5).
  Future<List<Member>> membersOf(LibraryEntry entry) async =>
      (await readLibrary(MountedFolderStorage(entry.libraryRoot)))?.members ??
      const [];

  /// Replaces the declared members of the library [entry] (SPEC §6.5).
  /// Then rescans it, to index them. In the turn of the library.
  Future<void> setMembers(LibraryEntry entry, List<Member> members) =>
      ref.read(libraryTurnsProvider).run(entry.id, () async {
        final storage = MountedFolderStorage(entry.libraryRoot);
        final library = await readLibrary(storage);
        if (library == null) return;
        await writeLibrary(storage, library.withMembers(members));
        _log.info(
          'Members of ${entry.displayName} set: '
          '${members.map((m) => m.name).join(', ')}',
        );
        await ref.read(libraryScansProvider).scan(entry);
      });

  /// Forgets [id]: settings and index only, files are left untouched. Its
  /// inventory running in the background is stopped first (left to resume
  /// if the library is added again). The index is cleared in the turn of
  /// the library, after a scan of it still running, which would store it
  /// again.
  Future<void> remove(LibraryId id) async {
    await ref.read(backgroundInventoriesProvider).stop(id);
    await ref
        .read(settingsProvider.notifier)
        .change((s) => s.removeLibrary(id));
    await ref
        .read(libraryTurnsProvider)
        .run(id, () => removeLibraryFromIndex(ref.read(indexPathProvider), id));
    ref.read(indexRevisionProvider.notifier).bump();
    // Reload the filter and views, cleared of the library.
    ref.invalidate(navigationProvider);
    _log.info('Removed library $id (files left untouched)');
  }
}

/// [_checkInventory] in an isolate (a top-level function: the closure holds
/// no state of the catalog).
Future<Report?> _checkInventoryIsolated(String root) =>
    Isolate.run(() => _checkInventory(root));

/// The inventory check of the latest migration of the folder [root]: its
/// gaps, none without migration, null when its inventory is not complete.
Future<Report?> _checkInventory(String root) async {
  final storage = MountedFolderStorage(root);
  final migration = await Migration.latest(storage);
  if (migration == null) return const Report();
  if (!migration.inventory.isComplete) return null;
  return migration.inventory.check(
    xxh3Hasher(storage),
    locate: migration.journal.locate,
  );
}

/// Same layout levels and render mapping.
bool sameLayout(Layout? a, Layout? b) =>
    jsonEncode(a?.toJson()) == jsonEncode(b?.toJson());

final libraryCatalogProvider = Provider<LibraryCatalog>(LibraryCatalog.new);

extension LibraryLookup on Ref {
  /// The configured library [id]. Throws [StateError] if it was removed.
  LibraryEntry libraryEntry(LibraryId id) =>
      read(settingsProvider).library(id) ??
      (throw StateError('Library $id is not configured'));
}

/// Owner of the versions the local member creates in a library (SPEC
/// §4.2): the local member if the library declares it, else none.
final localOwnerProvider = Provider.family<MemberId?, LibraryId>((ref, id) {
  final me = ref.watch(settingsProvider.select((s) => s.identity.memberId));
  final members =
      ref.watch(indexedLibrariesProvider)[id]?.members ?? const <Member>[];
  return members.any((m) => m.id == me) ? me : null;
});
