import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'content_hash.dart';
import 'library_path.dart';
import 'migration_journal.dart';

/// Thrown by [checkUndo]: the copies of these [rewrites] are missing or no
/// longer hold what was copied.
final class UnusableCopies implements Exception {
  const UnusableCopies(this.rewrites);

  final List<JournaledRewrite> rewrites;

  @override
  String toString() =>
      'Copies missing or damaged: ${[for (final r in rewrites) r.copy]}';
}

/// Throws unless [path], read from a journal, is a path inside the library:
/// a journal in a shared folder is not trusted to name any file.
void _checkInLibrary(String path) {
  if (path.isEmpty ||
      isAbsoluteReference(path) ||
      path.replaceAll(r'\', '/').split('/').contains('..')) {
    throw StateError('Path outside the library in the journal: $path');
  }
}

/// The rewrite of the line [op], its paths checked, its copy inside the
/// migration [folder].
JournaledRewrite _checkedRewrite(Map<String, dynamic> op, String folder) {
  final rewrite = JournaledRewrite.fromJson(op);
  final JournaledRewrite(:path, :copy) = rewrite;
  _checkInLibrary(path);
  _checkInLibrary(copy);
  if (!isWithin(copy, folder, caseSensitive: true)) {
    throw StateError('Copy of $path outside the migration: $copy');
  }
  return rewrite;
}

/// Whether the file [path] holds the content of [digest]: its size first,
/// then its hash, read chunk by chunk. False when there is no such file;
/// throws when it cannot be read.
Future<bool> holdsContent(
  RepositoryStorage storage,
  String path,
  ContentDigest digest,
) async {
  final entry = await storage.stat(path);
  if (entry == null || entry.isDirectory || entry.size != digest.size) {
    return false;
  }
  return await ContentDigest.of(storage.read(path)) == digest;
}

/// Checks the [operations] of a fix before its undo, changing nothing:
/// throws if a line names a path outside the library (a copy outside the
/// migration [folder]) or is an incomplete rewrite, then [UnusableCopies]
/// with every rewrite whose copy is not what was copied. A copy that cannot
/// be read throws its read error: it may be sound.
Future<void> checkUndo(
  RepositoryStorage storage,
  String folder,
  List<Map<String, dynamic>> operations,
) async {
  final rewrites = <JournaledRewrite>[];
  for (final op in operations) {
    switch (op) {
      case {'op': 'move', 'from': final String from, 'to': final String to}:
        _checkInLibrary(from);
        _checkInLibrary(to);
      case {
        'op': 'create' || 'createDir' || 'removeDir',
        'path': final String path,
      }:
        _checkInLibrary(path);
      case {'op': 'rewrite'}:
        rewrites.add(_checkedRewrite(op, folder));
    }
  }
  final unusable = [
    for (final r in rewrites)
      if (!await holdsContent(storage, r.copy, r.digest)) r,
  ];
  if (unusable.isNotEmpty) throw UnusableCopies(unusable);
}
