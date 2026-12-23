import 'dart:io';

import 'package:path/path.dart' as p;

import 'library_path.dart';
import 'node_file.dart';

/// Suffix of the temporary files used for atomic writes.
const tempSuffix = '.reaharvest-tmp';

/// Collab journal folder, at the library root (SPEC §6.3).
const collabFolderName = '.collab';

/// Migration inventories and original projects, at the library root
/// (SPEC §5.8).
const migrationFolderName = '.migration';

/// Folder of a title holding the files found outside any title by the
/// migration (SPEC §3.2, §5.8 step 4).
const unsortedFolderName = 'Unsorted';

/// Folder of a title holding its version folders (SPEC §3.2).
const versionsFolderName = 'Versions';

/// Reserved subfolders of a title (SPEC §3.2), lowercase: none is a
/// version; the version folders lie in `Versions/`.
const reservedTitleFolders = {'assets', 'unsorted', '.trash', 'versions'};

/// Path of the `Versions/` folder of the title folder [titleDir], holding
/// its version folders (SPEC §3.2).
String versionsDir(String titleDir) => joinPath(titleDir, versionsFolderName);

/// Whether [name] is the `Versions` folder of a title (case-insensitive).
bool isVersionsFolder(String name) =>
    name.toLowerCase() == versionsFolderName.toLowerCase();

/// Whether [name] is a reserved folder whose content holds no version: any
/// reserved folder but `Versions` ([isReservedFolder]).
bool isSetAsideFolder(String name) =>
    isReservedFolder(name) && !isVersionsFolder(name);

/// Folder of REAPER's timestamped backups, in a version (SPEC §3.2).
const backupsFolderName = 'Backups';

/// Version subfolders (SPEC §3.2), lowercase.
const reservedVersionFolders = {'media', 'renders', 'backups', '.history'};

/// Whether [name] is a reserved folder of a title (`Versions`, `Assets`,
/// `Unsorted`, `.trash`).
bool isReservedTitleFolder(String name) =>
    reservedTitleFolders.contains(name.toLowerCase());

/// Whether [name] is a reserved folder wherever it lies, as a layout level
/// or a title: `Unsorted` is reserved only directly in a title (SPEC §3.2),
/// so it is left out here.
bool isReservedOutsideTitle(String name) =>
    isReservedFolder(name) &&
    name.toLowerCase() != unsortedFolderName.toLowerCase();

/// Whether [name] is a reserved folder of a version (`Media`, `.history`…).
bool isReservedVersionFolder(String name) =>
    reservedVersionFolders.contains(name.toLowerCase());

/// Whether [name] is a reserved folder of a title or of a version
/// (case-insensitive): a name the application keeps for its own use.
bool isReservedFolder(String name) =>
    isReservedTitleFolder(name) || isReservedVersionFolder(name);

/// Folders never scanned for versions, wherever they are, lowercase:
/// REAPER backups, history and trash.
const _excludedFolders = {'backups', '.history', '.trash'};

const _excludedNames = {'.ds_store', 'desktop.ini', 'thumbs.db'};

const _excludedExtensions = {
  '.reapeaks',
  '.rpp-bak',
  '.rpp-undo',
  '.rpp-prox',
  '.reapindex',
  '.gdoc',
  '.gsheet',
  '.gslides',
  '.gdraw',
  '.gform',
  '.gmap',
  '.gsite',
  tempSuffix,
};

/// Whether [name] is a REAPER project file (case-insensitive).
bool isProjectFile(String name) => p.extension(name).toLowerCase() == '.rpp';

final _copyPatterns = [
  RegExp(r'^(.+) \(\d+\)$'),
  RegExp(r'^(.+) \([^()]*conflicted copy[^()]*\)$', caseSensitive: false),
  RegExp(r'^(.+)\.sync-conflict-.+$', caseSensitive: false),
];

/// Name of the original when [name] (a project without its extension, or a
/// folder) looks like a copy made by a cloud client or by hand, whatever the
/// provider (SPEC §3.0): `name (n)`, `name (… conflicted copy …)`,
/// `name.sync-conflict-…`; null otherwise.
String? copyOriginalName(String name) {
  for (final pattern in _copyPatterns) {
    if (pattern.firstMatch(name) case final m?) return m.group(1);
  }
  return null;
}

/// Audio, MIDI and video extensions REAPER imports as media, lowercase.
const _mediaExtensions = {
  '.wav', '.w64', '.rf64', '.bwf', '.aif', '.aiff', '.aifc', '.caf', //
  '.flac', '.wv', '.ogg', '.opus', '.mp3', '.m4a', '.aac', '.wma', //
  '.mid', '.midi', //
  '.mp4', '.m4v', '.mov', '.avi', '.mkv', '.webm', '.mpg', '.mpeg', '.wmv',
};

/// Whether [name] is a media file (audio, MIDI or video, case-insensitive).
bool isMediaFile(String name) =>
    _mediaExtensions.contains(p.extension(name).toLowerCase());

/// Whether the file [name] is excluded from sync and indexing (SPEC §3.2).
bool isExcludedFile(String name) =>
    isSystemFile(name) ||
    _excludedExtensions.contains(p.extension(name.toLowerCase()));

/// Whether the file [name] is a file the OS or the file explorer writes
/// (`desktop.ini`, `.DS_Store`, `Thumbs.db`, `._*`), case-insensitive.
bool isSystemFile(String name) {
  final lower = name.toLowerCase();
  return _excludedNames.contains(lower) || lower.startsWith('._');
}

/// Extension of a REAPER backup, lowercase.
const _backupExtension = '.rpp-bak';

/// Timestamp REAPER appends to a backup name.
final _backupTimestamp = RegExp(r'^-\d{4}-\d{2}-\d{2}_\d{4,6}$');

/// Whether the file [name] is a REAPER backup of the project named [stem]
/// (without extension), case-insensitive (SPEC §5.8 step 4):
/// `<stem>.rpp-bak` or `<stem>-<yyyy-MM-dd_HHmm[ss]>.rpp-bak`.
bool isBackupOf(String name, String stem) {
  final lower = name.toLowerCase();
  final project = stem.toLowerCase();
  if (!lower.endsWith(_backupExtension)) return false;
  final base = lower.substring(0, lower.length - _backupExtension.length);
  if (!base.startsWith(project)) return false;
  final rest = base.substring(project.length);
  return rest.isEmpty || _backupTimestamp.hasMatch(rest);
}

/// Whether the folder [name] is excluded from version scanning.
bool isExcludedFolder(String name) =>
    _excludedFolders.contains(name.toLowerCase());

/// Whether [name] can be a layout folder name on every OS: not empty, no
/// path separator or reserved character, no trailing dot or space, and no
/// leading dot (reserved for application files, SPEC §3.2).
bool isValidFolderName(String name) =>
    name.isNotEmpty &&
    !name.startsWith('.') &&
    !name.endsWith('.') &&
    !name.endsWith(' ') &&
    !RegExp(r'[<>:"/\\|?*\x00-\x1F]').hasMatch(name);

/// [name] made a valid folder name ([isValidFolderName]): each reserved
/// character replaced by `_`, leading dots and spaces and trailing dots and
/// spaces removed. Empty when nothing is left.
String folderForLabel(String name) => name
    .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
    .replaceFirst(RegExp(r'^[.\s]+'), '')
    .replaceFirst(RegExp(r'[.\s]+$'), '');

/// Whether [error] is a read failure (I/O error) or invalid content (bad
/// syntax or shape): the file is then unreadable, not a bug.
bool isReadFailure(Object error) =>
    error is IOException || error is FormatException || error is TypeError;

/// Whether the file [path] below the title folder [titleDir] is an other
/// file (SPEC §5.8 step 4): neither a project, a media, an excluded file nor
/// a node file, and in no reserved or excluded folder, at any depth
/// (`Versions/` aside: a document beside a project is one). It belongs in
/// the `Assets/` of its title.
bool isOtherFile(String titleDir, String path) {
  if (!isWithin(path, titleDir)) return false;
  final segments =
      (titleDir.isEmpty ? path : path.substring(titleDir.length + 1)).split(
        '/',
      );
  final name = segments.removeLast();
  return !isProjectFile(name) &&
      !isMediaFile(name) &&
      !isExcludedFile(name) &&
      name != nodeFileName &&
      !segments.any((s) => isSetAsideFolder(s) || isExcludedFolder(s));
}
