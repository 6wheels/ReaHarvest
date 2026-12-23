import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'content_hash.dart';
import 'conventions.dart';
import 'free_names.dart';
import 'inventory.dart';
import 'library_path.dart';
import 'migration_journal.dart';
import 'project_file.dart';

/// [RepositoryStorage] given to the fixes of a migration (SPEC §5.8 step
/// 5): every move and write is recorded in the [MigrationJournal] before it
/// is made, the raw original of an inventoried file is kept before its
/// first rewrite, a rewritten project keeps its date (its version date,
/// SPEC §4.2), and nothing is deleted. Every rewrite names a copy of the
/// content it replaces, so that its fix can be undone (#94): the original
/// when it is the first rewrite of an inventoried file, else a copy under
/// `fixes/<fix>/` in the migration folder; its line holds the size and hash
/// of what was copied. The folders a fix creates are
/// recorded before they are, and an empty folder is removed only after its
/// removal is recorded, never with what it holds.
final class GuardedStorage implements RepositoryStorage {
  /// Requires a complete [inventory]: no change before it.
  GuardedStorage(this._inner, this._inventory, this._journal) {
    if (!_inventory.isComplete) throw StateError('Inventory not complete');
  }

  final RepositoryStorage _inner;
  final Inventory _inventory;
  final MigrationJournal _journal;

  @override
  Future<List<StorageEntry>> list(String dir, {bool recursive = false}) =>
      _inner.list(dir, recursive: recursive);

  @override
  Future<StorageEntry?> stat(String path) => _inner.stat(path);

  @override
  Stream<List<int>> read(String path) => _inner.read(path);

  @override
  Future<void> write(String path, Stream<List<int>> content) async {
    final existing = await _inner.stat(path);
    if (existing == null) {
      await _recordMissingFolders(parentOf(path));
      await _journal.recordCreate(path);
      await _inner.write(path, content);
      return;
    }
    final copy = await _freeOriginal(path) ?? await _freeCopy(path);
    final digester = ContentDigester();
    await copyKeepingProjectDate(_inner, path, copy, onChunk: digester.add);
    await _journal.recordRewrite(
      JournaledRewrite(path, existing.modified, copy, digester.digest),
    );
    await _inner.write(path, content);
    if (isProjectFile(path)) await _inner.setModified(path, existing.modified);
  }

  /// Where to keep the raw file at [path]: in `originals/` under its
  /// inventory path, or null if it is not inventoried or already kept.
  Future<String?> _freeOriginal(String path) async {
    final origin = _journal.origin(path);
    if (origin == null || _inventory.entryOf(origin) == null) return null;
    final copy = _inventory.originalPath(origin);
    return await _inner.stat(copy) == null ? copy : null;
  }

  /// Where else to keep the raw file at [path]: a free name under
  /// `fixes/<fix>/`.
  Future<String> _freeCopy(String path) {
    final fix = _journal.openFix ?? 0;
    return freePath(_inner, '${_inventory.folder}/fixes/$fix/$path');
  }

  /// Allowed in `.migration/` only.
  @override
  Future<void> append(String path, List<int> bytes) async {
    if (path.split('/').first != migrationFolderName) {
      throw UnsupportedError('No append outside $migrationFolderName: $path');
    }
    await _inner.append(path, bytes);
  }

  @override
  Future<void> setModified(String path, DateTime modified) =>
      _inner.setModified(path, modified);

  /// Refused before it is recorded when [from] is missing or [to] exists:
  /// a recorded move then leaves [to] present and [from] absent only if it
  /// was made, which its undo relies on.
  @override
  Future<void> move(String from, String to) async {
    if (await _inner.stat(from) == null) {
      throw StateError('No source to move: $from');
    }
    if (await _inner.stat(to) != null) {
      throw StateError('Move target exists: $to');
    }
    await _recordMissingFolders(parentOf(to));
    await _journal.recordMove(from, to);
    await _inner.move(from, to);
  }

  @override
  Future<void> createDirectory(String path) async {
    await _recordMissingFolders(path);
    await _inner.createDirectory(path);
  }

  /// Records the creation of [dir] and of its missing parents, the top one
  /// first, when they are absent: the undo removes them once empty.
  Future<void> _recordMissingFolders(String dir) async {
    final missing = <String>[];
    for (var d = dir; d.isNotEmpty; d = parentOf(d)) {
      if (await _inner.stat(d) != null) break;
      missing.add(d);
    }
    for (final d in missing.reversed) {
      await _journal.recordCreateDir(d);
    }
  }

  @override
  Future<void> delete(String path) async =>
      throw UnsupportedError('No file is deleted during a migration: $path');

  /// Removes the folder [path] when it is empty (SPEC §5.8 step 5): checked
  /// first, then the removal recorded, then made, never recursive. Throws
  /// [FolderKept], the folder left in place, when it holds anything (a file
  /// added since the plan) or its removal fails. A missing folder is left
  /// as it is.
  @override
  Future<void> deleteEmptyDirectory(String path) async {
    final entry = await _inner.stat(path);
    if (entry == null) return;
    if (!entry.isDirectory) throw FolderKept(path, 'Not a folder');
    if ((await _inner.list(path)).isNotEmpty) {
      throw FolderKept(path, 'Not empty');
    }
    await _journal.recordRemoveDir(path);
    try {
      await _inner.deleteEmptyDirectory(path);
    } on Object catch (error) {
      // Something came into it meanwhile: it stays, nothing is lost.
      throw FolderKept(path, '$error');
    }
  }
}

/// Thrown by [GuardedStorage.deleteEmptyDirectory]: the folder [path] is
/// left in place, for the [reason] given.
final class FolderKept implements Exception {
  const FolderKept(this.path, this.reason);

  final String path;
  final String reason;

  @override
  String toString() => 'Folder kept: $path ($reason)';
}
