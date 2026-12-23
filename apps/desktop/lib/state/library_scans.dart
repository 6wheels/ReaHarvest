import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_turns.dart';
import 'providers.dart';
import 'report_paths.dart';
import 'tasks.dart';

final _log = Logger('library.scans');

/// The folder of a library cannot be read (drive unmounted, file missing).
final class LibraryUnavailableException implements Exception {
  const LibraryUnavailableException(this.root);

  final String root;

  @override
  String toString() => 'Library unavailable at $root';
}

/// Number of scans running (a scan task, or a scan or rescan of a library):
/// the library page tells a scan from an empty library with it.
class ScanActivity extends Notifier<int> {
  @override
  int build() => 0;

  /// Runs [action], counted as a scan.
  Future<T> counted<T>(Future<T> Function() action) async {
    state++;
    try {
      return await action();
    } finally {
      if (ref.mounted) state--;
    }
  }
}

final scanActiveProvider = NotifierProvider<ScanActivity, int>(
  ScanActivity.new,
);

/// Scans of the libraries into the local index (SPEC §5.1, §5.2, §8).
class LibraryScans {
  LibraryScans(this.ref);

  final Ref ref;

  Future<T> _counted<T>(Future<T> Function() action) =>
      ref.read(scanActiveProvider.notifier).counted(action);

  /// Scans every configured library, one after the other, as a background
  /// task cancellable between two libraries (SPEC §5.2), each in the turn
  /// of its library ([LibraryTurns]). A failed library does not stop the
  /// others; it is reported. A [full] scan reads every file again, changed
  /// or not.
  Future<void> scanAll({bool full = false}) =>
      _counted(() => _scanAll(full: full));

  Future<void> _scanAll({bool full = false}) async {
    final entries = ref.read(settingsProvider).libraries;
    if (entries.isEmpty) return;
    await ref.read(tasksProvider.notifier).run(
      (l10n) => full ? l10n.taskFullScan : l10n.taskScanAll,
      subject: entries.map(scanSubject).join('\n'),
      briefLog: true,
      (task) async {
        var report = const Report();
        for (final (i, entry) in entries.indexed) {
          task.checkCancelled();
          try {
            report += await ref
                .read(libraryTurnsProvider)
                .run(entry.id, () => _scanReport(entry, full: full));
          } on Object catch (error) {
            report += Report({
              ReportKind.scanFailed: [ReportItem(entry.libraryRoot, '$error')],
            });
          }
          task.progress((i + 1) / entries.length);
        }
        return report;
      },
    );
  }

  /// Scans [entry]; failures are only logged, the library stays configured
  /// and is scanned again on next start. Takes no turn: for the rescan that
  /// ends a change, inside the turn of [entry] ([LibraryTurns]).
  Future<void> scan(LibraryEntry entry, {bool full = false}) async {
    try {
      await _scanReport(entry, full: full);
    } on Object catch (error) {
      _log.warning('Scan of ${entry.displayName} failed', error);
    }
  }

  /// Scans [entry] like [scan], but throws its failure, an unavailable
  /// library included: for a change that must not run on a stale index.
  Future<void> refresh(LibraryEntry entry) =>
      _counted(() => _scanLibrary(entry));

  /// Scans again the folder of [title] of [entry] only, in an isolate,
  /// after an action on one of its versions (SPEC §8); the whole library is
  /// scanned instead ([scan]) when the title is not indexed, when its folder
  /// is no longer a title (the folders around it may have changed), or when
  /// its scan fails (folder moved meanwhile…). Failures are only logged.
  /// Takes no turn: inside the turn of [entry]. The projects of [reread]
  /// (library paths), rewritten by the action keeping their size and date
  /// (SPEC §4.2), are read again: by a full scan in the fallback.
  Future<void> rescanTitle(
    LibraryEntry entry,
    Title title, {
    Set<String> reread = const {},
  }) async {
    try {
      if (await _rescanTitle(entry, title, reread)) return;
    } on Object catch (error) {
      _log.warning(
        'Rescan of ${title.path} of ${entry.displayName} failed, '
        'the whole library is scanned',
        error,
      );
    }
    await scan(entry, full: reread.isNotEmpty);
  }

  /// Rescans the folder of [title] from its stored rows only, in an
  /// isolate that writes the index; false when the whole library must be
  /// scanned instead.
  Future<bool> _rescanTitle(
    LibraryEntry entry,
    Title title,
    Set<String> reread,
  ) async {
    final library = await readLibrary(MountedFolderStorage(entry.libraryRoot));
    if (library == null) return false;
    final stored = await _counted(
      () => scanTitleIntoIndex(
        ref.read(indexPathProvider),
        entry.rootOf(title.source),
        library,
        title.path,
        reread: reread,
        source: title.source,
      ),
    );
    if (!stored) return false;
    ref.read(indexRevisionProvider.notifier).bump();
    _log.info('Rescanned ${title.path} of ${entry.displayName}');
    return true;
  }

  /// Scans [entry] as a task whose report is shown at the end, in the turn
  /// of its library. The report opens at the end unless [openReport] is
  /// false (the caller shows the result itself).
  Future<void> scanTask(LibraryEntry entry, {bool openReport = true}) => ref
      .read(tasksProvider.notifier)
      .run(
        (l10n) => l10n.taskScan(entry.displayName),
        (_) => _scanReport(entry),
        openReport: openReport,
        library: entry.id,
        subject: scanSubject(entry),
        briefLog: true,
      );

  /// Scans each root of [entry] in an isolate that writes the index
  /// ([scanIntoIndex]): the repository without any write, the workspace
  /// writing its missing node files (SPEC §3.2, #181); incrementally from
  /// the stored scan unless [full] (the files rewritten by a migration
  /// since read again).
  /// Unavailable libraries are skipped. Reports the problems found (SPEC
  /// §5.2), with absolute paths.
  Future<Report> _scanReport(LibraryEntry entry, {bool full = false}) async {
    try {
      return await _counted(() => _scanLibrary(entry, full: full));
    } on LibraryUnavailableException catch (error) {
      return Report({
        ReportKind.libraryUnavailable: [ReportItem(error.root)],
      });
    }
  }

  /// The scan of [_scanReport]; throws [LibraryUnavailableException].
  Future<Report> _scanLibrary(LibraryEntry entry, {bool full = false}) async {
    final root = entry.libraryRoot;
    final storage = MountedFolderStorage(root);
    final library = await readLibrary(storage);
    if (library == null) {
      _log.warning('Library ${entry.displayName} unavailable at $root');
      throw LibraryUnavailableException(root);
    }
    var report = const Report();
    for (final source in entry.rootKinds) {
      final folder = entry.rootOf(source);
      final issues = await scanIntoIndex(
        ref.read(indexPathProvider),
        folder,
        library,
        full: full,
        source: source,
      );
      ref.read(indexRevisionProvider.notifier).bump();
      int count(ReportKind kind) => issues.items[kind]?.length ?? 0;
      final corrupted = count(ReportKind.corrupted);
      final total = issues.items.values.fold(0, (n, i) => n + i.length);
      _log.info(
        'Scanned ${entry.displayName} (${source.name}): '
        '${total - corrupted - count(ReportKind.orphanNode)} to sort, '
        '$corrupted corrupted',
      );
      report += rootedReport(folder, issues);
    }
    return report;
  }
}

/// The library [entry] as the subject of a scan report: its name and its
/// path (SPEC §5.2).
String scanSubject(LibraryEntry entry) =>
    '${entry.displayName} — ${entry.libraryRoot}';

final libraryScansProvider = Provider<LibraryScans>(LibraryScans.new);

extension LibraryScan on Ref {
  /// Scans [entry], failures only logged ([LibraryScans.scan]), inside the
  /// turn of [entry].
  Future<void> scanLibrary(LibraryEntry entry) =>
      read(libraryScansProvider).scan(entry);

  /// Scans again the folder of [title] of [entry] only, failures only
  /// logged ([LibraryScans.rescanTitle]), inside the turn of [entry].
  Future<void> rescanTitle(
    LibraryEntry entry,
    Title title, {
    Set<String> reread = const {},
  }) => read(libraryScansProvider).rescanTitle(entry, title, reread: reread);
}
