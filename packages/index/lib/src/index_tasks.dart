import 'dart:isolate';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'local_index.dart';

// Writes of the index, each in a background isolate through its own
// connection (SPEC §7.1): the UI isolate only reads the index, read-only
// ([LocalIndex.open]), and refreshes what it shows when the future
// completes.

/// Creates the index at [indexPath], or rebuilds it if its schema changed,
/// before a read-only connection opens it.
Future<void> createIndex(String indexPath) =>
    Isolate.run(() => LocalIndex.open(indexPath).close());

/// Scans [root], the root [source] of [library], following it ([scan]),
/// incrementally from the scan of that root stored at [indexPath] unless
/// [full], and stores the result for that root. A repository is scanned
/// without any write, a workspace writes its missing node files (SPEC
/// §3.2). Returns the issues found, corrupted and orphan node files
/// included, with paths relative to [root]. Nothing is stored if the scan
/// fails.
Future<Report> scanIntoIndex(
  String indexPath,
  String root,
  Library library, {
  bool full = false,
  RootKind source = RootKind.workspace,
}) => _withIndex(indexPath, (index) async {
  final previous = full ? null : index.scanResult(library.id, source: source);
  final result = await scan(
    MountedFolderStorage(root),
    library,
    previous: previous,
    journalPosition: previous?.journalPosition,
    writeNodes: source == RootKind.workspace,
  );
  index.update(library, result, source: source);
  return result.issues +
      Report({
        ReportKind.corrupted: [for (final p in result.corrupted) ReportItem(p)],
        ReportKind.orphanNode: [
          for (final p in result.orphanNodes) ReportItem(p),
        ],
      });
});

/// Scans again the title folder [titlePath] of [library] at [root], its
/// root [source], only ([scanTitle]), from its rows stored at [indexPath],
/// and stores the result. False, with nothing stored, when the title is
/// not indexed or the folder is no longer a title: the whole library must
/// be scanned instead.
/// The files of [reread] are read again, changed or not.
Future<bool> scanTitleIntoIndex(
  String indexPath,
  String root,
  Library library,
  String titlePath, {
  Set<String> reread = const {},
  RootKind source = RootKind.workspace,
}) => _withIndex(indexPath, (index) async {
  final stored = index.storedTitle(library.id, titlePath, source: source);
  if (stored == null) return false;
  final result = await scanTitle(
    MountedFolderStorage(root),
    library,
    stored.titles.single,
    stored: stored,
    reread: reread,
  );
  if (result.title == null) return false;
  index.updateTitle(library, titlePath, result, source: source);
  return true;
});

/// Removes the library [id] and everything indexed for it.
Future<void> removeLibraryFromIndex(String indexPath, LibraryId id) =>
    _withIndex(indexPath, (index) async => index.removeLibrary(id));

/// Runs [task] in a background isolate on a writing connection to the
/// index at [indexPath], closed at the end.
Future<T> _withIndex<T>(
  String indexPath,
  Future<T> Function(LocalIndex index) task,
) => Isolate.run(() async {
  final index = LocalIndex.open(indexPath);
  try {
    return await task(index);
  } finally {
    index.close();
  }
});
