import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_rpp/reaharvest_rpp.dart';

import 'adoption.dart';
import 'free_names.dart';
import 'library_path.dart';
import 'project_file.dart';
import 'conventions.dart';
import 'scaffold.dart';

/// Project written when a blank version is created without a template:
/// REAPER fills in its defaults on the first save.
const blankProject = '<REAPER_PROJECT 0.1 "7.0" 0\n>\n';

/// Name offered for a new version of the title [title], for its folder and
/// its `.RPP` (SPEC §5.4): `<title> - <label>`, followed by the name of its
/// [owner] when it is not the current member. Empty parts are left out.
String suggestedVersionName(String title, String label, {String? owner}) => [
  title,
  label,
  ?owner,
].map((s) => s.trim()).where((s) => s.isNotEmpty).join(' - ');

/// Whether [name] can name a version folder and its `.RPP` (SPEC §3.2): a
/// valid folder name, none of the names the application keeps for itself
/// ([isReservedFolder]: `Assets`, `Media`, `Backups`…, in any case).
bool isValidVersionName(String name) =>
    isValidFolderName(name) &&
    name.trim().isNotEmpty &&
    !isReservedFolder(name.trim());

/// Thrown by an action on a version folder holding several projects (a
/// *Save As* in place): it would also act on the other ones; the folder is
/// sorted first ("To sort", SPEC §3.2).
final class SharedVersionFolderException implements Exception {
  const SharedVersionFolderException(this.folder);

  /// Library path of the folder.
  final String folder;

  @override
  String toString() => 'Several projects in the version folder $folder';
}

/// Sets the render target of the project at [projectPath] to `Renders`,
/// the folder of its version (SPEC §4.3, §7.3, #84): a targeted patch of the
/// `RENDER_FILE` line of `createVersion`, the date of the project kept
/// (SPEC §4.2), `RENDER_PATTERN` and the existing renders untouched. Nothing
/// is written when the project already says it.
Future<void> setRenderTarget(
  RepositoryStorage storage,
  String projectPath,
) async {
  final modified = (await storage.stat(projectPath))?.modified;
  final (:text, :encoding) = await readProject(storage, projectPath);
  final patched = setRootAttribute(text, 'RENDER_FILE', [rendersFolderName]);
  if (patched == text) return;
  await writeProject(
    storage,
    projectPath,
    patched,
    encoding,
    modified: modified,
  );
}

/// Creates the version [name] in the title folder [titleDir], blank or from
/// the project [template] (SPEC §5.4): the folder `Versions/<name>/` holding
/// `<name>.RPP`, `Media/` and `Renders/`; the id of [metadata] written in
/// the project's EXTSTATE, its label and owner in the title's node file
/// (first), record path `Media` and render folder `Renders`. Returns the
/// path of the project. Throws [ArgumentError] on an invalid name,
/// [StateError] if the folder exists or the title has no node file.
Future<String> createVersion(
  RepositoryStorage storage,
  String titleDir,
  String name,
  VersionMetadata metadata, {
  String? template,
}) async {
  final folder = await _newVersionFolder(
    storage,
    await _versionsFolder(storage, titleDir),
    name,
  );
  await writeVersionEntries(storage, titleDir, metadata);
  var text = template ?? blankProject;
  final record = RppProject.parse(text).document.root.line('RECORD_PATH');
  text = setRootAttribute(text, 'RECORD_PATH', [
    mediaFolderName,
    record?.params.elementAtOrNull(1) ?? '',
  ]);
  text = setRootAttribute(text, 'RENDER_FILE', [rendersFolderName]);
  text = setExtState(text, VersionMetadata.section, metadata.toExtState());
  final path = joinPath(folder, '$name.RPP');
  await writeProject(storage, path, text, ProjectEncoding.utf8);
  await _createVersionFolders(storage, folder);
  return path;
}

/// Duplicates the version [source] of the title [titleDir] as the version
/// [name] (SPEC §5.4): a new version folder with the project, under the new
/// name and with the id of [metadata] (label and owner in the node file),
/// and a copy of `Media/` keeping the dates of its files; `Renders/` is
/// created empty, `.history/` is not copied. Throws like [createVersion].
Future<String> duplicateVersion(
  RepositoryStorage storage,
  String titleDir,
  Version source,
  String name,
  VersionMetadata metadata,
) async {
  final from = _folderOf(titleDir, source);
  final folder = await _newVersionFolder(
    storage,
    await _versionsFolder(storage, titleDir),
    name,
  );
  await writeVersionEntries(storage, titleDir, metadata);
  final (:text, :encoding) = await readProject(
    storage,
    joinPath(titleDir, source.fileName),
  );
  final path = joinPath(folder, '$name${p.posix.extension(source.fileName)}');
  await writeProject(
    storage,
    path,
    setExtState(text, VersionMetadata.section, metadata.toExtState()),
    encoding,
  );
  final media = joinPath(from, mediaFolderName);
  if (await storage.stat(media) case final e? when e.isDirectory) {
    for (final e in await storage.list(media, recursive: true)) {
      if (e.isDirectory) continue;
      final copy = joinPath(folder, e.path.substring(from.length + 1));
      await storage.write(copy, storage.read(e.path));
      await storage.setModified(copy, e.modified);
    }
  }
  await _createVersionFolders(storage, folder);
  return path;
}

/// Renames the version [version] of the title [titleDir] to [name]: its
/// folder and its `.RPP` together (SPEC §5.4), a change of case included;
/// its identity is kept by its EXTSTATE. Returns the new path of the
/// project. Throws like [createVersion], and
/// [SharedVersionFolderException] when its folder holds other projects.
Future<String> renameVersion(
  RepositoryStorage storage,
  String titleDir,
  Version version,
  String name,
) async {
  var folder = _folderOf(titleDir, version);
  final current = p.posix.basename(folder);
  await _checkSingleProject(storage, folder);
  if (name != current) {
    final target = name.toLowerCase() == current.toLowerCase()
        ? _versionFolder(parentOf(folder), name)
        : await _newVersionFolder(storage, parentOf(folder), name);
    await _move(storage, folder, target);
    folder = target;
  }
  final file = p.posix.basename(version.fileName);
  final renamed = '$name${p.posix.extension(file)}';
  if (renamed != file) {
    await _move(storage, joinPath(folder, file), joinPath(folder, renamed));
  }
  return joinPath(folder, renamed);
}

/// Moves the version [version] of the title [titleDir] to the title's
/// `.trash/`: its whole folder; in a free tree, its `.RPP` alone, into a
/// `.trash/` next to it (SPEC §3.3). Suffixed on a name clash. Returns its
/// path in the trash. Throws [SharedVersionFolderException] when its folder
/// holds other projects.
Future<String> deleteVersion(
  RepositoryStorage storage,
  String titleDir,
  Version version,
) async {
  final inFolder = version.folder != null;
  final from = inFolder
      ? _folderOf(titleDir, version)
      : joinPath(titleDir, version.fileName);
  if (inFolder) await _checkSingleProject(storage, from);
  // A version folder goes to the trash of its title, not of `Versions/`.
  final trash = joinPath(inFolder ? titleDir : parentOf(from), trashFolderName);
  final to = await freePath(
    storage,
    joinPath(trash, p.posix.basename(from)),
    folder: inFolder,
  );
  await storage.move(from, to);
  return to;
}

/// Moves every version folder of the title [titleDir] but the ones of
/// [keep] to its `.trash/` (UI: « Garder uniquement ces versions… », SPEC
/// §5.4), suffixed on a name clash. Returns their paths in the trash. The
/// versions are identified by their folder: a version not adopted has no
/// id. Throws [ArgumentError] when [keep] is empty, [StateError] when the
/// folder of a kept version is gone (renamed outside the application since
/// the last scan), and [SharedVersionFolderException] when it holds other
/// projects: nothing is moved then.
Future<List<String>> keepOnlyVersion(
  RepositoryStorage storage,
  String titleDir,
  Iterable<Version> keep,
) async {
  if (keep.isEmpty) throw ArgumentError.value(keep, 'keep', 'Keep a version');
  final kept = <String>{};
  for (final version in keep) {
    final folder = _folderOf(titleDir, version);
    if (await storage.stat(folder) case final e? when e.isDirectory) {
      await _checkSingleProject(storage, folder);
    } else {
      throw StateError('Version folder not found: $folder');
    }
    kept.add(folder.toLowerCase());
  }
  final trashed = <String>[];
  // It exists: the kept folders lie in it.
  final versions = await _versionsFolder(storage, titleDir);
  for (final e in await storage.list(versions)) {
    // Compared without case: the folder may differ in case only on a
    // case-insensitive file system.
    if (!e.isDirectory ||
        kept.contains(e.path.toLowerCase()) ||
        isReservedFolder(p.posix.basename(e.path)) ||
        !(await storage.list(e.path)).any((f) => isProjectFile(f.path))) {
      continue;
    }
    final to = await freePath(
      storage,
      joinPath(joinPath(titleDir, trashFolderName), p.posix.basename(e.path)),
      folder: true,
    );
    await storage.move(e.path, to);
    trashed.add(to);
  }
  return trashed;
}

/// Entries directly in the trash folders of the title [titleDir]: version
/// folders, projects of a free tree and assets. A folder has the size of
/// the files below it.
Future<List<StorageEntry>> readTrash(
  RepositoryStorage storage,
  String titleDir,
) async {
  final entries = <String, StorageEntry>{};
  final sizes = <String, int>{};
  for (final e in await storage.list(titleDir, recursive: true)) {
    final segments = e.path.split('/');
    final i = segments.indexWhere((s) => s.toLowerCase() == trashFolderName);
    if (i < 0 || i == segments.length - 1) continue;
    final entry = segments.take(i + 2).join('/');
    if (entry == e.path) entries[entry] = e;
    if (!e.isDirectory) sizes[entry] = (sizes[entry] ?? 0) + e.size;
  }
  return [
    for (final e in entries.values)
      StorageEntry(
        path: e.path,
        isDirectory: e.isDirectory,
        size: sizes[e.path] ?? 0,
        modified: e.modified,
      ),
  ];
}

/// Permanently deletes the trash entries [paths] of the title [titleDir],
/// folders with everything below them (UI: purge, SPEC §5.4). Throws
/// [ArgumentError] for a path that is not directly in one of its trash
/// folders.
Future<void> purgeTrash(
  RepositoryStorage storage,
  String titleDir,
  Iterable<String> paths,
) async {
  for (final path in paths) {
    if (!isWithin(path, titleDir, caseSensitive: true) || !_isInTrash(path)) {
      throw ArgumentError.value(path, 'paths', 'Not in the trash');
    }
  }
  for (final path in paths) {
    await storage.delete(path);
  }
}

/// The `Versions/` folder of the title [titleDir], in the case it has
/// (SPEC §3.2), or [versionsDir] when it has none yet: created by the
/// first version.
Future<String> _versionsFolder(
  RepositoryStorage storage,
  String titleDir,
) async {
  if (await storage.stat(titleDir) case StorageEntry(isDirectory: true)) {
    for (final e in await storage.list(titleDir)) {
      if (e.isDirectory && isVersionsFolder(p.posix.basename(e.path))) {
        return e.path;
      }
    }
  }
  return versionsDir(titleDir);
}

/// Path of a new version folder [name] in the `Versions/` folder
/// [versions], checked.
Future<String> _newVersionFolder(
  RepositoryStorage storage,
  String versions,
  String name,
) async {
  final folder = _versionFolder(versions, name);
  if (await storage.stat(folder) != null) {
    throw StateError('Version already exists: $folder');
  }
  return folder;
}

/// Path of the version folder [name] in the `Versions/` folder [versions];
/// throws [ArgumentError] on an invalid name.
String _versionFolder(String versions, String name) {
  if (!isValidVersionName(name)) {
    throw ArgumentError.value(name, 'name', 'Invalid version name');
  }
  return joinPath(versions, name);
}

/// Throws [SharedVersionFolderException] when [folder] holds several
/// projects.
Future<void> _checkSingleProject(
  RepositoryStorage storage,
  String folder,
) async {
  final projects = [
    for (final e in await storage.list(folder))
      if (!e.isDirectory && isProjectFile(e.path)) e,
  ];
  if (projects.length > 1) throw SharedVersionFolderException(folder);
}

/// Moves [from] to [to]; through a temporary name when they differ in case
/// only, which a case-insensitive file system sees as one path.
Future<void> _move(RepositoryStorage storage, String from, String to) async {
  if (from.toLowerCase() != to.toLowerCase()) {
    return storage.move(from, to);
  }
  final temporary = await freePath(storage, '$to.renaming', folder: true);
  await storage.move(from, temporary);
  await storage.move(temporary, to);
}

Future<void> _createVersionFolders(
  RepositoryStorage storage,
  String folder,
) async {
  for (final name in versionFolders) {
    await storage.createDirectory(joinPath(folder, name));
  }
}

/// Path of the folder of [version] of the title [titleDir] (in its
/// `Versions/`); throws [ArgumentError] in a free tree, which has no
/// version folders.
String _folderOf(String titleDir, Version version) => version.folder == null
    ? throw ArgumentError.value(version.fileName, 'version', 'No folder')
    : parentOf(joinPath(titleDir, version.fileName));

bool _isInTrash(String path) {
  final segments = path.split('/');
  return segments.length > 1 &&
      segments[segments.length - 2].toLowerCase() == trashFolderName;
}
