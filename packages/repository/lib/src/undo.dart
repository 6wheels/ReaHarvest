import 'dart:isolate';

import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'content_hash.dart';
import 'conventions.dart';
import 'free_names.dart';
import 'library_path.dart';
import 'migration.dart';
import 'migration_journal.dart';
import 'mounted_folder_storage.dart';
import 'project_file.dart';
import 'undo_check.dart';

/// A fix left to undo (SPEC §5.8 step 5, #94): failed and not undone, or
/// interrupted. [folder] is its migration folder, [path] the library path
/// of the folder or project it was fixing.
typedef UnfinishedFix = ({String folder, int fix, String path});

/// Thrown by a batch of fixes while a fix of the library is left to undo.
final class FixToUndo implements Exception {
  const FixToUndo(this.path);

  /// Library path of the fix to undo.
  final String path;

  @override
  String toString() => 'The fix of $path must be undone first';
}

/// The fix left to undo in the latest migration of [storage], or null. A
/// batch refuses to run while there is one: it can only be there. Reads
/// the journal only, not the inventory.
Future<UnfinishedFix?> unfinishedFixIn(RepositoryStorage storage) async {
  final folder = await Migration.latestFolder(storage);
  if (folder == null) return null;
  final journal = await MigrationJournal.read(storage, folder);
  final fix = journal.unfinishedFix;
  if (fix == null) return null;
  return (folder: folder, fix: fix, path: journal.pathOf(fix) ?? '');
}

/// Moves the temporary file left by the last of [operations], a write cut by
/// the end of the application, into `undone/` of the migration [folder]: the
/// folders the fix created are then empty again. Only the last one can have
/// left one: a write that fails removes its own.
Future<void> _setAsideTemporaryFile(
  RepositoryStorage storage,
  String folder,
  List<Map<String, dynamic>> operations,
) async {
  if (operations.lastOrNull case {
    'op': 'rewrite' || 'create',
    'path': final String path,
  }) {
    final left = '$path$tempSuffix';
    if (await storage.stat(left) case StorageEntry(isDirectory: false)) {
      await storage.move(left, await freePath(storage, '$folder/undone/$left'));
    }
  }
}

/// Undoes the fix [fix] of [migration] (SPEC §5.8 step 5, #94), on the
/// [storage] of the library (not the guarded one: the steps of an undo are
/// not journaled), between an `undoStart` and an `undoEnd` line. Its
/// operations, read again from the journal (an append that threw may have
/// reached the disk), are reversed from the last one:
/// - a move is moved back when its target exists and its source does not;
///   with no target, it was not made or is already undone; with both, the
///   source came back since (REAPER, a sync client) and the undo stops;
/// - a rewritten file still there gets back the copy named by its line,
///   with the date of the line; the content it had, unless it is already
///   the one of the line, is kept first under `<migration>/replaced/`;
/// - a created file still there is moved to `<migration>/undone/`, unless
///   an earlier move of the fix, already undone, put a file back there;
/// - a folder removed by the fix is created again;
/// - a folder created by the fix is removed when it is empty, left in
///   place otherwise.
///
/// First, the temporary file left by its last operation is moved to
/// `<migration>/undone/`. No file is deleted. Each step can be repeated: an
/// interrupted undo is run again from the start. Throws before any change if
/// the lines or the copies of the fix do not allow its undo ([checkUndo]);
/// throws, leaving the fix to undo, if a step fails.
/// Returns the fix as [ReportKind.fixUndone].
Future<Report> undoFix(
  RepositoryStorage storage,
  Migration migration,
  int fix,
) async {
  final journal = await MigrationJournal.read(storage, migration.folder);
  final operations = journal.operationsOf(fix);
  // Checked before the first change: no undo stopped halfway for good.
  await checkUndo(storage, migration.folder, operations);
  await journal.startUndo(fix);
  await _setAsideTemporaryFile(storage, migration.folder, operations);
  for (final (i, op) in operations.indexed.toList().reversed) {
    switch (op) {
      case {'op': 'move', 'from': final String from, 'to': final String to}:
        if (await storage.stat(to) == null) continue;
        if (await storage.stat(from) != null) {
          throw StateError('Cannot move $to back: $from exists again');
        }
        await storage.move(to, from);
      case {'op': 'rewrite'}:
        final JournaledRewrite(:path, :modified, :copy, :digest) =
            JournaledRewrite.fromJson(op);
        // Absent: moved back already by an interrupted undo.
        if (await storage.stat(path) == null) continue;
        // What the copy replaces may hold work saved since the fix.
        if (!await holdsContent(storage, path, digest)) {
          await copyKeepingProjectDate(
            storage,
            path,
            await freePath(storage, '${migration.folder}/replaced/$path'),
          );
          await storage.write(path, storage.read(copy));
        }
        await storage.setModified(path, modified);
      case {'op': 'create', 'path': final String path}:
        // On a resumed undo, the file there may be the one a move of the
        // fix took away, already moved back.
        var movedBack = false;
        for (final before in operations.take(i)) {
          if (before
              case {
                'op': 'move',
                'from': final String from,
                'to': final String to,
              }
              when from == path && await storage.stat(to) == null) {
            movedBack = true;
          }
        }
        if (movedBack) continue;
        if (await storage.stat(path) case StorageEntry(isDirectory: false)) {
          await storage.move(
            path,
            await freePath(storage, '${migration.folder}/undone/$path'),
          );
        }
      case {'op': 'removeDir', 'path': final String path}:
        // Created again where its folder is (already there on a resumed
        // undo); on a resumed undo, its folder may be moved back already.
        final parent = parentOf(path);
        if (parent.isEmpty || await storage.stat(parent) != null) {
          await storage.createDirectory(path);
        }
      case {'op': 'createDir', 'path': final String path}:
        // Removed only when empty: a file put there since stays with it.
        if (await storage.stat(path) case StorageEntry(isDirectory: true)
            when (await storage.list(path)).isEmpty) {
          try {
            await storage.deleteEmptyDirectory(path);
          } on Object {
            // A file came in since its check: the folder stays, with it.
          }
        }
    }
  }
  await journal.endUndo(fix);
  return Report({
    ReportKind.fixUndone: [ReportItem(journal.pathOf(fix) ?? '')],
  });
}

/// Report of the undo of the fix of [path] stopped by [error], the fix left
/// to undo: its reason, or the copies to put back, each under its file.
Report undoFailure(String path, Object error) => switch (error) {
  UnusableCopies(:final rewrites) => Report({
    ReportKind.undoFailed: [ReportItem(path)],
    ReportKind.undoCopyUnusable: [
      for (final r in rewrites) ReportItem(r.path, r.copy),
    ],
  }),
  _ => Report({
    ReportKind.undoFailed: [ReportItem(path, '$error')],
  }),
};

/// Undoes the fix left to undo in [storage] ([unfinishedFixIn], [undoFix]),
/// then checks the inventory of its migration, hashing with [hash]. Returns
/// the undo and the gaps of the check; empty when there is nothing to undo.
/// A failed undo is reported ([undoFailure]), without check; an error of the
/// check is thrown.
Future<Report> undoUnfinishedFix(
  RepositoryStorage storage, {
  required ContentHash hash,
}) async {
  final migration = await Migration.latest(storage);
  final fix = migration?.journal.unfinishedFix;
  if (fix == null) return const Report();
  final Report undone;
  try {
    undone = await undoFix(storage, migration!, fix);
  } on Object catch (error) {
    // Whatever stopped it, the fix is left to undo and the report says why.
    return undoFailure(migration!.journal.pathOf(fix) ?? '', error);
  }
  final journal = await MigrationJournal.read(storage, migration.folder);
  return undone + await migration.inventory.check(hash, locate: journal.locate);
}

/// [unfinishedFixIn] of the library folder [root], in an isolate.
Future<UnfinishedFix?> unfinishedFixOn(String root) =>
    Isolate.run(() => unfinishedFixIn(MountedFolderStorage(root)));

/// [undoUnfinishedFix] of the library folder [root], in an isolate,
/// hashing with `hasherOf(storage)` ([hasherOf] must be a top-level
/// function).
Future<Report> undoUnfinishedFixOn(
  String root, {
  required ContentHash Function(RepositoryStorage) hasherOf,
}) => Isolate.run(() {
  final storage = MountedFolderStorage(root);
  return undoUnfinishedFix(storage, hash: hasherOf(storage));
});
