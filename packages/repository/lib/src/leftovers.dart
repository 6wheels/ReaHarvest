import 'package:path/path.dart' as p;

import 'conventions.dart';
import 'library_path.dart';
import 'node_file.dart';

/// An entry of a title folder: its library path, whether it is a folder,
/// and its size (0 for a folder).
typedef TitleEntry = ({String path, bool isDirectory, int size});

/// A leftover of a title folder (SPEC §3.2, §5.8 step 3, #304): its
/// top-level [path], whether it [isDirectory], the bytes of its files, and
/// the folders below it, the deepest first; [empty] when it holds no file
/// (a folder, empty or holding only empty folders).
typedef Leftover = ({
  String path,
  bool isDirectory,
  int size,
  bool empty,
  List<String> folders,
});

/// The leftovers of the title folder [title], whose [entries] are every
/// file and folder below it; sorted by path. A top-level entry is an entry
/// directly in the title, its reserved folders (`Versions/`, `Assets/`,
/// `Unsorted/`, `.trash/`), its node file and the system files aside, or
/// an entry directly in its `Versions/` folder, the system files and the
/// node file aside. It is a leftover unless it holds (or is) a kept file: a
/// project, or a file [kept] tells (an other file, a file a project
/// references or names…); nor is any top-level entry beside a project: a
/// project and its folder stay as they are, with all they hold.
List<Leftover> titleLeftovers(
  String title,
  Iterable<TitleEntry> entries,
  bool Function(String file) kept,
) {
  final lowerTitle = title.toLowerCase();
  String? versions;
  for (final e in entries) {
    if (e.isDirectory &&
        parentOf(e.path).toLowerCase() == lowerTitle &&
        isVersionsFolder(p.posix.basename(e.path))) {
      versions = e.path.toLowerCase();
    }
  }
  bool top(String parent) {
    final lower = parent.toLowerCase();
    return lower == lowerTitle || lower == versions;
  }

  final tops = <String, TitleEntry>{};
  // Folders holding a project directly: everything in them stays.
  final beside = <String>{};
  for (final e in entries) {
    final parent = parentOf(e.path);
    if (!top(parent)) continue;
    final name = p.posix.basename(e.path);
    if (!e.isDirectory && isProjectFile(name)) beside.add(parent.toLowerCase());
    final aside = e.isDirectory
        ? parent.toLowerCase() == lowerTitle && isReservedTitleFolder(name)
        : name == nodeFileName || isSystemFile(name);
    if (!aside) tops[e.path.toLowerCase()] = e;
  }
  final held = <String>{};
  final keeping = <String>{};
  final sizes = <String, int>{};
  final folders = <String, List<String>>{};
  for (final e in entries) {
    String? owner;
    for (
      var d = e.path;
      d.isNotEmpty && d.toLowerCase() != lowerTitle;
      d = parentOf(d)
    ) {
      if (tops.containsKey(d.toLowerCase())) {
        owner = d.toLowerCase();
        break;
      }
    }
    if (owner == null) continue;
    if (e.isDirectory) {
      if (e.path.toLowerCase() != owner) {
        folders.putIfAbsent(owner, () => []).add(e.path);
      }
      continue;
    }
    held.add(owner);
    sizes[owner] = (sizes[owner] ?? 0) + e.size;
    if (isProjectFile(e.path) || kept(e.path)) keeping.add(owner);
  }
  int depth(String path) => '/'.allMatches(path).length;
  return [
    for (final MapEntry(key: key, value: e) in tops.entries)
      if (!keeping.contains(key) &&
          !beside.contains(parentOf(e.path).toLowerCase()))
        (
          path: e.path,
          isDirectory: e.isDirectory,
          size: sizes[key] ?? 0,
          empty: !held.contains(key),
          folders: (folders[key] ?? [])
            ..sort((a, b) => depth(b).compareTo(depth(a))),
        ),
  ]..sort((a, b) => a.path.compareTo(b.path));
}
