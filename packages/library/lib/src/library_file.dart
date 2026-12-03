import 'dart:convert';

import 'package:reaharvest_domain/reaharvest_domain.dart';

/// Name of the library description file, at the library root (SPEC §6.5).
const libraryFileName = '.library.json';

/// Layout templates provided out of the box (SPEC §3.1).
enum LayoutTemplate {
  classic,
  projectOriented,
  film;

  Layout create() => switch (this) {
    classic => Layout.classic(),
    projectOriented => Layout.projectOriented(),
    film => Layout.film(),
  };
}

/// Reads `.library.json` from [storage] (the repository root in cloud and
/// collab modes, the workspace root in local mode), or null if absent.
Future<Library?> readLibrary(RepositoryStorage storage) async {
  if (await storage.stat(libraryFileName) == null) return null;
  final text = await utf8.decodeStream(storage.read(libraryFileName));
  return Library.fromJson((jsonDecode(text) as Map).cast());
}

/// Writes `.library.json` atomically to [storage].
Future<void> writeLibrary(RepositoryStorage storage, Library library) {
  final text = const JsonEncoder.withIndent('  ').convert(library.toJson());
  return storage.write(libraryFileName, Stream.value(utf8.encode('$text\n')));
}

/// Finishes the organization of the collab library in [storage]: writes
/// `ready: true` in its `.library.json`, the other fields kept (SPEC §5.8
/// step 6). Throws [StateError] when there is no collab library.
Future<void> finishOrganization(RepositoryStorage storage) async {
  final library = await readLibrary(storage);
  if (library?.collab == null) throw StateError('No collab library');
  await writeLibrary(storage, library!.withReady());
}

/// Adds the intermediate folders of the existing [paths] (folders or
/// titles, moved or created there) to the known values of the library in
/// [storage], when it declares some (SPEC §3.1): a value created by a move
/// is no longer reported as unknown. The paths are looked for in [tree]
/// (by default [storage]): the workspace of a library whose `.library.json`
/// lies in its repository (#181). Returns the values added, joined with
/// `/`.
Future<List<String>> addKnownPaths(
  RepositoryStorage storage,
  List<String> paths, {
  RepositoryStorage? tree,
}) async {
  final library = await readLibrary(storage);
  final layout = library?.layout;
  if (library == null || layout == null || library.knownValues.isEmpty) {
    return const [];
  }
  var known = library.knownValues;
  final added = <String>[];
  for (final path in paths) {
    final values = path.split('/').take(layout.levels.length - 1).toList();
    if (!known.knows(values) && await (tree ?? storage).stat(path) != null) {
      known = known.withPath(values);
      added.add(values.join('/'));
    }
  }
  if (added.isNotEmpty) {
    await writeLibrary(storage, library.withKnownValues(known));
  }
  return added;
}

/// Writes `.collab/<memberId>/<clientId>/client.json` in [repository] (SPEC
/// §5.1, §6.3): the computer name and the date of the installation
/// [clientId] acting as [memberId]. Returns its path in the repository.
Future<String> writeClientFile(
  RepositoryStorage repository, {
  required MemberId memberId,
  required String clientId,
  required String computerName,
  required DateTime date,
}) async {
  final path = '.collab/$memberId/$clientId/client.json';
  final text = const JsonEncoder.withIndent('  ').convert({
    'computerName': computerName,
    'date': date.toUtc().toIso8601String(),
  });
  await repository.write(path, Stream.value(utf8.encode('$text\n')));
  return path;
}
