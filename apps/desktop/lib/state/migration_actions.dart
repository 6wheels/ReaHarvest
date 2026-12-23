import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart' show xxh3Hasher;
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import '../l10n/app_localizations.dart';
import 'background_inventory.dart';
import 'infra/title_turn.dart';
import 'library_catalog.dart';
import 'library_scans.dart';
import 'library_turns.dart';
import 'navigation.dart';
import 'providers.dart';
import 'report_paths.dart';
import 'tasks.dart';

final _log = Logger('library.migration');

/// Migration of a library: preview and fixes, and undo of an interrupted fix
/// (SPEC §5.8).
class MigrationActions {
  MigrationActions(this.ref);

  final Ref ref;

  /// The turns of the libraries: a batch of fixes, an undo and the search
  /// for a fix left to undo never run together on a library (a fix being
  /// applied looks interrupted), nor with another writer.
  LibraryTurns get _turns => ref.read(libraryTurnsProvider);

  /// Plans of the migration [fixes] of the root [source] of [library], by
  /// path of fix (dry run, SPEC §5.8 step 4, [planFixesOn]): computed in an
  /// isolate, from the media usage of that indexed root; nothing is
  /// written. Where it stands is given to [onProgress].
  PlanPreview preview(
    LibraryId library,
    List<MigrationFix> fixes, {
    RootKind source = RootKind.workspace,
    void Function(PreviewProgress progress)? onProgress,
  }) {
    final entry = ref.libraryEntry(library);
    return planFixesOn(
      entry.rootOf(source),
      fixes,
      usage: _usage(library, source),
      onProgress: onProgress,
    );
  }

  /// Projects using each media of the root [source] of [library], from the
  /// index.
  Map<String, List<String>> _usage(LibraryId library, RootKind source) =>
      mediaUsage(
        ref.read(localIndexProvider).scanResult(library, source: source) ??
            const ScanResult(),
      );

  /// Applies the migration [fixes] to the root [source] of [library] (SPEC
  /// §5.8 step 4, #181: the fixes of a workspace run in it), as a task
  /// whose report is shown at the end. Then rescans.
  Future<Report?> fix(
    LibraryId library,
    List<MigrationFix> fixes, {
    RootKind source = RootKind.workspace,
  }) => _fix(
    ref.libraryEntry(library),
    source,
    fixes,
    (l10n) => l10n.taskFix(fixes.length),
  );

  /// The fix bringing the media of the adopted [version] of [title], in its
  /// own version folder, into its `Media/` (#84).
  static OrganizeVersionMedia versionMediaFix(Title title, Version version) =>
      OrganizeVersionMedia(
        FixVersion(
          joinPath(title.path, version.fileName),
          folder: version.folder!,
          label: version.metadata?.label ?? '',
        ),
      );

  /// Applies the fix of the media of [version] of [title]
  /// ([versionMediaFix]) in the root of the title, as [fix] does: a task
  /// whose report is shown at the end, then the rescan of the library.
  Future<Report?> organizeVersionMedia(Title title, Version version) => fix(
    title.libraryId,
    [versionMediaFix(title, version)],
    source: title.source,
  );

  /// Runs [fixes] on [entry] as a batch in one isolate, so that no file is
  /// lost (SPEC §5.8 step 5, [runMigrationBatchOn]) in its root [source],
  /// its steps shown under the task. Then, also after a cancellation, the
  /// values of the folders moved or declared join the known values (in the
  /// `.library.json` of the library root, SPEC §3.0) and the library is
  /// rescanned.
  /// A cancelled batch ends the task with the report of what was done.
  /// While a fix of the library is left to undo, runs nothing and offers
  /// to undo it instead ([_offerUndo]). Runs in the turn of the library
  /// ([LibraryTurns]): while it is taken, its task is shown at once,
  /// queued, and ends cancelled if a fix is left to undo.
  Future<Report?> _fix(
    LibraryEntry entry,
    RootKind source,
    List<MigrationFix> fixes,
    String Function(AppLocalizations l10n) label,
  ) {
    final tasks = ref.read(tasksProvider.notifier);
    // Free turn: a fix left to undo is offered before any task is shown.
    if (!_turns.isBusy(entry.id)) {
      return _turns.run(entry.id, () async {
        if (await _offerUndo(entry)) return null;
        return tasks.run(
          label,
          (task) => _batch(entry, source, fixes, task),
          openReport: true,
          foreground: true,
        );
      });
    }
    return tasks.run(
      label,
      (task) async {
        if (await _offerUndo(entry)) throw const TaskCancelled();
        return _batch(entry, source, fixes, task);
      },
      openReport: true,
      foreground: true,
      library: entry.id,
    );
  }

  /// The batch of [_fix], under its [task]: once REAPER is closed, on an
  /// index read again, as a project saved since the last scan may use
  /// another media.
  Future<Report> _batch(
    LibraryEntry entry,
    RootKind source,
    List<MigrationFix> fixes,
    TaskControl task,
  ) async {
    final root = entry.rootOf(source);
    await ref.reaperClosed(task);
    task.step((l10n) => l10n.taskStepScan);
    await ref.read(libraryScansProvider).refresh(entry);
    task.checkCancelled();
    // From the index: stale for the titles changed by the previous fixes
    // of the batch, which can only copy more, never break a reference
    // (SPEC §5.8).
    final usage = _usage(entry.id, source);
    // The first inventory, taken in the background, is resumed by the
    // batch in the foreground (SPEC §5.8 step 2).
    if (root == entry.libraryRoot) {
      await ref.read(backgroundInventoriesProvider).stop(entry.id);
    }
    BatchResult? result;
    try {
      result = await runMigrationBatchOn(
        root,
        fixes,
        usage: usage,
        hasherOf: xxh3Hasher,
        reporter: MigrationTaskReporter(task, entry.displayName),
      );
    } finally {
      // Also after a cancellation: the library shows what was moved.
      task.step((l10n) => l10n.taskStepScan);
      if (result != null) {
        final added = await addKnownPaths(
          MountedFolderStorage(entry.libraryRoot),
          result.knownPaths,
          tree: MountedFolderStorage(root),
        );
        _logKnownValues(entry, added);
      }
      await ref.scanLibrary(entry);
    }
    final report = rootedReport(root, result.report);
    // What was done before stopping is kept: the report tells it.
    if (result.cancelled) throw TaskCancelled(report);
    return report;
  }

  void _logKnownValues(LibraryEntry entry, Iterable<String> added) {
    if (added.isEmpty) return;
    _log.info(
      'Known values of ${entry.displayName} added: ${added.join(', ')}',
    );
  }

  /// Offers to undo the fix left to undo in [entry], in any of its roots,
  /// if any (SPEC §5.8 step 5, #94): the dialog of
  /// [interruptedFixesProvider]. Returns whether there is one. Runs in the
  /// turn of the library.
  Future<bool> offerUndo(LibraryEntry entry) =>
      _turns.run(entry.id, () => _offerUndo(entry));

  /// [offerUndo], inside the turn of the library.
  Future<bool> _offerUndo(LibraryEntry entry) async {
    final library = ref.read(indexedLibrariesProvider)[entry.id];
    final me = ref.read(settingsProvider).identity.memberId;
    for (final source in entry.rootKinds) {
      // The repository is fixed by its creator only (SPEC §5.8 step 6).
      if (source == RootKind.repository &&
          library != null &&
          !canFixRepository(library, me)) {
        continue;
      }
      final fix = await unfinishedFixOn(entry.rootOf(source));
      if (fix == null) continue;
      _log.warning(
        'Fix of ${fix.path} in ${entry.displayName} (${source.name}) left '
        'to undo (${fix.folder}, fix ${fix.fix})',
      );
      ref.read(interruptedFixesProvider.notifier).offer((
        library: entry.id,
        source: source,
        name: entry.displayName,
        path: fix.path,
      ));
      return true;
    }
    return false;
  }

  /// Scans every library, then offers to undo the fixes left to undo
  /// ([offerUndo]), then resumes the first inventories of the libraries
  /// being organized ([BackgroundInventories.resume]): what the application
  /// does when it starts.
  Future<void> startup() async {
    await ref.read(libraryScansProvider).scanAll();
    for (final entry in ref.read(settingsProvider).libraries) {
      try {
        await offerUndo(entry);
      } on Object catch (error) {
        _log.warning('Journal of ${entry.displayName} unreadable', error);
      }
    }
    await ref.read(backgroundInventoriesProvider).resume();
  }

  /// Undoes the fix left to undo in the root [source] of [library] (SPEC
  /// §5.8 step 5, [undoUnfinishedFixOn]), as a task whose report opens at
  /// the end, once REAPER is closed: the fix stays to undo when the user
  /// gives up. Then rescans. Runs in the turn of the library.
  Future<Report?> undoInterruptedFix(
    LibraryId library, {
    RootKind source = RootKind.workspace,
  }) {
    final entry = ref.libraryEntry(library);
    final root = entry.rootOf(source);
    return ref
        .read(tasksProvider.notifier)
        .run(
          (l10n) => l10n.taskUndoFix,
          (task) async {
            await ref.reaperClosed(task);
            try {
              return rootedReport(
                root,
                await undoUnfinishedFixOn(root, hasherOf: xxh3Hasher),
              );
            } finally {
              task.step((l10n) => l10n.taskStepScan);
              await ref.scanLibrary(entry);
            }
          },
          openReport: true,
          foreground: true,
          library: library,
        );
  }
}

final migrationActionsProvider = Provider<MigrationActions>(
  MigrationActions.new,
);

/// A root of a library: where a batch of fixes runs (#181).
typedef FixRoot = (LibraryId, RootKind);

/// A fix left to undo in a library, offered to be undone: the library, the
/// root it was made in, its display name and the library path of the fix.
typedef InterruptedFix = ({
  LibraryId library,
  RootKind source,
  String name,
  String path,
});

/// Fixes offered to be undone, one per library, oldest first; the
/// interface shows them one after the other (SPEC §5.8 step 5, #94).
class InterruptedFixes extends Notifier<List<InterruptedFix>> {
  @override
  List<InterruptedFix> build() => const [];

  /// Offers [fix], unless its library already has one offered.
  void offer(InterruptedFix fix) {
    if (state.any((f) => f.library == fix.library)) return;
    state = [...state, fix];
  }

  /// Removes the offer of [library], answered.
  void answered(LibraryId library) =>
      state = [...state.where((f) => f.library != library)];
}

final interruptedFixesProvider =
    NotifierProvider<InterruptedFixes, List<InterruptedFix>>(
      InterruptedFixes.new,
    );
