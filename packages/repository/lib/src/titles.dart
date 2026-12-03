import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'library_path.dart';

/// A title cannot move to [path]: a folder is already there (SPEC §5.2).
final class TitleTargetExistsException implements Exception {
  const TitleTargetExistsException(this.path);

  /// Library path of the folder in the way.
  final String path;

  @override
  String toString() => 'A folder already exists at $path';
}

/// Moves the title folder [from] to the layout position [to] of the same
/// library (UI: « Déplacer… », SPEC §5.2), creating the level folders that
/// are missing. Throws [TitleTargetExistsException], nothing written, when
/// [to] exists: nothing is ever overwritten. When a change fails, the level
/// folders created by this call, and only those, are removed when empty
/// before the failure is rethrown.
Future<void> moveTitle(
  RepositoryStorage storage,
  String from,
  String to,
) async {
  if (await storage.stat(to) != null) throw TitleTargetExistsException(to);
  // The level folders missing above [to], the highest first.
  final missing = <String>[];
  for (
    var dir = parentOf(to);
    dir.isNotEmpty && await storage.stat(dir) == null;
    dir = parentOf(dir)
  ) {
    missing.insert(0, dir);
  }
  final created = <String>[];
  try {
    for (final dir in missing) {
      await storage.createDirectory(dir);
      created.add(dir);
    }
    await storage.move(from, to);
  } on Object {
    for (final dir in created.reversed) {
      try {
        if ((await storage.list(dir)).isEmpty) await storage.delete(dir);
      } on Object {
        // Best effort: the failure to rethrow is the first one.
        break;
      }
    }
    rethrow;
  }
}
