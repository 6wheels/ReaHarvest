import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'local_index.dart';
import 'title_figures.dart';

typedef _Entry = ({Title title, TitleFigures figures, List<IndexedFile> files});

/// Number of entries of every "largest" list.
const _top = 5;

/// An asset of a title with its size.
typedef AssetFigure = ({Title title, String path, int size});

/// Figures over a set of titles (SPEC §5.2), computed from the index only.
/// A library with two roots counts one title per path: the workspace copy
/// when it exists, else the repository copy.
final class LibraryStatistics {
  /// [filesOf] gives the indexed files of a title folder; [isMissing] tells
  /// whether a plugin is missing on this machine; [libraries] are the
  /// libraries counted, each with a row in [libraries] even without a title;
  /// [statuses] is the ordered status list, the last one meaning done
  /// (SPEC §5.9).
  factory LibraryStatistics(
    Iterable<Title> titles, {
    required Iterable<IndexedFile> Function(Title title) filesOf,
    Iterable<LibraryId> libraries = const [],
    bool Function(PluginRef plugin)? isMissing,
    List<String> statuses = Title.defaultStatuses,
  }) {
    final chosen = <(LibraryId, String), Title>{};
    for (final t in titles) {
      final key = (t.libraryId, t.path);
      final other = chosen[key];
      if (other == null || (other.isReadOnly && !t.isReadOnly)) {
        chosen[key] = t;
      }
    }
    return LibraryStatistics._(
      [for (final t in chosen.values) _entry(t, filesOf(t).toList())],
      libraries.toList(),
      isMissing,
      statuses,
    );
  }

  static _Entry _entry(Title title, List<IndexedFile> files) =>
      (title: title, figures: figuresOf(title, files), files: files);

  LibraryStatistics._(
    this._entries,
    this._libraryIds,
    this._isMissing,
    this.statuses,
  );

  final List<_Entry> _entries;
  final List<LibraryId> _libraryIds;
  final bool Function(PluginRef plugin)? _isMissing;

  /// The ordered status list; the last one is "done".
  final List<String> statuses;

  int get titles => _entries.length;

  int get versions => _entries.fold(0, (a, e) => a + e.figures.versions);

  int get backups => _entries.fold(0, (a, e) => a + e.figures.backups);

  /// Bytes used on disk.
  int get size => _entries.fold(0, (a, e) => a + e.figures.total);

  /// Bytes of the `.trash/` folders.
  int get reclaimable =>
      _entries.fold(0, (a, e) => a + e.figures.sizes[FigurePart.trash]!);

  /// Versions per title; 0 without a title.
  double get averageVersions => titles == 0 ? 0 : versions / titles;

  /// The title with the most versions; null without a title.
  late final ({Title title, int count})? mostVersions = _best(
    _entries.map((e) => (title: e.title, count: e.figures.versions)),
    (e) => e.count,
  );

  /// The title with the most items in its latest version; null when none
  /// is known.
  late final ({Title title, int count})? mostItems = _best(
    _entries.map(
      (e) => (title: e.title, count: _latest(e.title)?.itemCount ?? 0),
    ),
    (e) => e.count,
  );

  /// One row per library, the biggest first; a library without a title
  /// has zeros.
  late final List<({LibraryId library, int titles, int versions, int size})>
  libraries = () {
    final rows = <LibraryId, List<int>>{
      for (final id in _libraryIds) id: [0, 0, 0],
    };
    for (final e in _entries) {
      final r = rows.putIfAbsent(e.title.libraryId, () => [0, 0, 0]);
      r[0]++;
      r[1] += e.figures.versions;
      r[2] += e.figures.total;
    }
    return [
      for (final MapEntry(:key, :value) in rows.entries)
        (library: key, titles: value[0], versions: value[1], size: value[2]),
    ]..sort((a, b) => b.size.compareTo(a.size));
  }();

  /// Titles per status key: the [statuses] first, in order (also at 0), then
  /// the other keys sorted alphabetically; "No status" is [withoutStatus].
  late final Map<String, int> byStatus = () {
    final counts = <String, int>{};
    for (final e in _entries) {
      if (e.title.status case final s?) counts[s] = (counts[s] ?? 0) + 1;
    }
    return {
      for (final s in statuses) s: counts[s] ?? 0,
      for (final s
          in counts.keys.where((s) => !statuses.contains(s)).toList()..sort())
        s: counts[s]!,
    };
  }();

  int get withoutStatus => _entries.where((e) => e.title.status == null).length;

  /// Titles whose status is the last of [statuses].
  int get done => _entries.where((e) => e.title.status == statuses.last).length;

  int get notDone => titles - done;

  /// The biggest versions.
  late final List<({Title title, Version version})> largestVersions = _sorted([
    for (final e in _entries)
      for (final v in e.title.versions) (title: e.title, version: v),
  ], (e) => e.version.size);

  /// The biggest titles, trash included.
  late final List<({Title title, int size})> largestTitles = _sorted([
    for (final e in _entries) (title: e.title, size: e.figures.total),
  ], (e) => e.size);

  /// The biggest files of the `Assets/` folders.
  late final List<AssetFigure> largestAssets = _sorted([
    for (final e in _entries)
      for (final f in e.files)
        if (_assetPath(e.title, f.path) case final path?)
          (title: e.title, path: path, size: f.stamp.size),
  ], (e) => e.size);

  /// Missing plugins (distinct), with the number of titles using each,
  /// the most used first.
  late final List<({PluginRef plugin, int titles})> missingPlugins = () {
    final isMissing = _isMissing;
    if (isMissing == null) return const <({PluginRef plugin, int titles})>[];
    final counts = <String, ({PluginRef plugin, int titles})>{};
    for (final e in _entries) {
      final seen = <String>{};
      for (final v in e.title.versions) {
        for (final p in v.plugins) {
          final key = '${p.kind}|${p.identifier}';
          if (!seen.add(key) || !isMissing(p)) continue;
          final n = counts[key]?.titles ?? 0;
          counts[key] = (plugin: p, titles: n + 1);
        }
      }
    }
    return counts.values.toList()..sort((a, b) {
      final byTitles = b.titles.compareTo(a.titles);
      return byTitles != 0 ? byTitles : a.plugin.name.compareTo(b.plugin.name);
    });
  }();

  /// Path of [file] below the `Assets/` folder of [title]; null when it is
  /// not an asset.
  static String? _assetPath(Title title, String file) {
    final prefix = title.path.isEmpty ? '' : '${title.path}/';
    if (!file.startsWith(prefix)) return null;
    final rest = file.substring(prefix.length);
    final slash = rest.indexOf('/');
    if (slash < 0 || rest.substring(0, slash).toLowerCase() != 'assets') {
      return null;
    }
    return rest.substring(slash + 1);
  }

  static Version? _latest(Title title) => title.versions.isEmpty
      ? null
      : title.versions.reduce((a, b) => b.modified.isAfter(a.modified) ? b : a);

  static List<T> _sorted<T>(List<T> items, int Function(T) value) =>
      (items..sort((a, b) => value(b).compareTo(value(a)))).take(_top).toList();

  static T? _best<T>(Iterable<T> items, int Function(T) value) {
    T? best;
    for (final i in items) {
      if (best == null || value(i) > value(best)) best = i;
    }
    return best == null || value(best) == 0 ? null : best;
  }
}

/// The files of [files] below the folder of each title of [titles], by
/// title path: one pass over the files, whatever the number of titles.
Map<String, List<IndexedFile>> filesByTitlePath(
  Iterable<Title> titles,
  Iterable<IndexedFile> files,
) {
  final grouped = {for (final t in titles) t.path: <IndexedFile>[]};
  final root = grouped[''];
  for (final f in files) {
    root?.add(f);
    for (var i = f.path.indexOf('/'); i >= 0; i = f.path.indexOf('/', i + 1)) {
      grouped[f.path.substring(0, i)]?.add(f);
    }
  }
  return grouped;
}
