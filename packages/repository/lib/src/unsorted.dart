import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'conventions.dart';
import 'free_names.dart';
import 'library_path.dart';
import 'scaffold.dart';

/// Files directly in the `Unsorted/` folder of the title [titleDir] (SPEC
/// §5.8 step 4), by name; subfolders are ignored. Empty when the folder is
/// missing.
Future<List<StorageEntry>> readUnsorted(
  RepositoryStorage storage,
  String titleDir,
) async {
  final folder = await _unsortedFolder(storage, titleDir);
  if (folder == null) return const [];
  return [
    for (final e in await storage.list(folder))
      if (!e.isDirectory) e,
  ]..sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
}

/// Moves the unsorted file [path] of the title [titleDir] to its `.trash/`,
/// suffixed on a name clash (UI: « Mettre à la corbeille »). Returns its
/// path in the trash. Throws [ArgumentError] when [path] is not a file
/// directly in `Unsorted/`.
Future<String> trashUnsorted(
  RepositoryStorage storage,
  String titleDir,
  String path,
) async {
  await _check(storage, titleDir, path);
  final to = await freePath(
    storage,
    joinPath(joinPath(titleDir, trashFolderName), p.posix.basename(path)),
  );
  await storage.move(path, to);
  return to;
}

/// Permanently deletes the unsorted file [path] of the title [titleDir]
/// (explicit deletion only). Throws [ArgumentError] when [path] is not a
/// file directly in `Unsorted/`.
Future<void> deleteUnsorted(
  RepositoryStorage storage,
  String titleDir,
  String path,
) async {
  await _check(storage, titleDir, path);
  await storage.delete(path);
}

Future<void> _check(
  RepositoryStorage storage,
  String titleDir,
  String path,
) async {
  final files = await readUnsorted(storage, titleDir);
  if (!files.any((e) => e.path == path)) {
    throw ArgumentError.value(path, 'path', 'Not an unsorted file');
  }
}

/// The `Unsorted/` folder of [titleDir], whatever its case; null if absent.
Future<String?> _unsortedFolder(
  RepositoryStorage storage,
  String titleDir,
) async {
  for (final e in await storage.list(titleDir)) {
    if (e.isDirectory &&
        p.posix.basename(e.path).toLowerCase() ==
            unsortedFolderName.toLowerCase()) {
      return e.path;
    }
  }
  return null;
}
