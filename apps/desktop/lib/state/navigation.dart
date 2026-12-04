import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_reaper/reaharvest_reaper.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart'
    show ScanCandidate, ScanResult;
import 'package:reaharvest_rpp/reaharvest_rpp.dart';

import 'providers.dart';
import 'reaper.dart';

/// Search, filters, display mode and saved views, kept between sessions
/// (SPEC §5.2).
class NavigationNotifier extends Notifier<NavigationSettings> {
  Timer? _saveQuery;

  @override
  NavigationSettings build() {
    ref.onDispose(() => _saveQuery?.cancel());
    return ref.read(settingsProvider).navigation;
  }

  /// Sets the search query; saved once typing pauses.
  void setQuery(String query) {
    if (query == state.query) return;
    state = state.copyWith(query: query);
    _saveQuery?.cancel();
    _saveQuery = Timer(const Duration(milliseconds: 600), _save);
  }

  void setFilter(TitleFilter filter) => _set(state.copyWith(filter: filter));

  void setDisplayMode(DisplayMode mode) =>
      _set(state.copyWith(displayMode: mode));

  /// Saves the current search and filters as [name], replacing a view of
  /// the same name.
  void saveView(String name) => _set(
    state.copyWith(
      savedViews: [
        ...state.savedViews.where((v) => v.name != name),
        SavedView(name: name, query: state.query, filter: state.filter),
      ],
    ),
  );

  void deleteView(String name) => _set(
    state.copyWith(
      savedViews: [...state.savedViews.where((v) => v.name != name)],
    ),
  );

  void applyView(SavedView view) =>
      _set(state.copyWith(query: view.query, filter: view.filter));

  void _set(NavigationSettings value) {
    state = value;
    _save();
  }

  void _save() {
    _saveQuery?.cancel();
    final navigation = state;
    unawaited(
      ref
          .read(settingsProvider.notifier)
          .change((s) => s.copyWith(navigation: navigation)),
    );
  }
}

final navigationProvider =
    NotifierProvider<NavigationNotifier, NavigationSettings>(
      NavigationNotifier.new,
    );

/// Plugins known to REAPER on this machine; null when the caches cannot be
/// read.
final pluginCacheProvider = FutureProvider<PluginCache?>((ref) async {
  final resources = ref.watch(reaperResourcesProvider);
  if (resources == null) return null;
  try {
    return await PluginCache.load(resources);
  } on Object {
    return null;
  }
});

/// Whether [plugin] is known to be missing on this machine.
bool pluginMissing(PluginCache cache, PluginRef plugin) =>
    cache.status(
      RppPlugin(
        kind: plugin.kind,
        name: plugin.name,
        identifier: plugin.identifier,
      ),
    ) ==
    PluginStatus.missing;

/// Plugins of [version] known to be missing on this machine.
List<PluginRef> missingPlugins(PluginCache cache, Version version) => [
  for (final p in version.plugins)
    if (pluginMissing(cache, p)) p,
];

/// Titles having a version that uses a missing plugin (empty until the
/// plugin caches are read).
final titlesMissingPluginsProvider = Provider<Set<NodeId>>((ref) {
  final cache = ref.watch(pluginCacheProvider).value;
  if (cache == null) return const {};
  return {
    for (final t in ref.watch(titlesProvider))
      if (t.versions.any((v) => missingPlugins(cache, v).isNotEmpty)) t.id,
  };
});

/// Titles having a version whose project has missing media, as the scan
/// reported them.
final titlesMissingMediaProvider = Provider<Set<NodeId>>((ref) {
  final reported = {
    for (final i in ref.watch(issuesProvider))
      if (i.kind == ReportKind.missingMedia) (i.library, i.item.path),
  };
  if (reported.isEmpty) return const {};
  return {
    for (final t in ref.watch(titlesProvider))
      if (t.versions.any(
        (v) => reported.contains((
          t.libraryId,
          t.path.isEmpty ? v.fileName : '${t.path}/${v.fileName}',
        )),
      ))
        t.id,
  };
});

/// Display names of the version owners: the members declared in the
/// indexed libraries (SPEC §6.5), and the local member.
final ownerNamesProvider = Provider<Map<MemberId, String>>((ref) {
  final identity = ref.watch(settingsProvider.select((s) => s.identity));
  return {
    for (final library in ref.watch(indexedLibrariesProvider).values)
      for (final m in library.members) m.id: m.name,
    identity.memberId: identity.displayName,
  };
});

/// Tempo of the latest version that has one; null when unknown.
int? tempoOf(Title t) {
  final dated = [...t.versions.where((v) => v.tempo != null)]
    ..sort((a, b) => b.modified.compareTo(a.modified));
  return dated.firstOrNull?.tempo?.round();
}

/// Modification date of the latest version; null without versions.
DateTime? lastModified(Title t) => t.versions.isEmpty
    ? null
    : t.versions.map((v) => v.modified).reduce((a, b) => a.isAfter(b) ? a : b);

/// Values a filter can take, from all the titles (SPEC §5.2).
typedef FilterOptions = ({
  /// Non-leaf layout levels and their values, by level key.
  List<({LayoutLevel level, List<String> values})> levels,
  List<LibraryEntry> libraries,
  List<LibraryMode> modes,
  List<String> statuses,
  List<MemberId> owners,
  List<String> tags,
  bool missingPlugins,
  bool missingMedia,
  bool noVersion,
  bool toAdopt,
});

final filterOptionsProvider = Provider<FilterOptions>((ref) {
  final titles = ref.watch(titlesProvider);
  final libraries = ref.watch(indexedLibrariesProvider);
  final levels = <String, LayoutLevel>{};
  for (final l in libraries.values) {
    // Free tree libraries have no layout, hence no level filters.
    final layoutLevels = l.layout?.levels ?? const <LayoutLevel>[];
    if (layoutLevels.isEmpty) continue;
    for (final level in layoutLevels.take(layoutLevels.length - 1)) {
      levels.putIfAbsent(level.key, () => level);
    }
  }
  final usedLibraries = {for (final t in titles) t.libraryId};
  final statuses = {for (final t in titles) ?t.status};
  return (
    levels: [
      for (final level in levels.values)
        (
          level: level,
          values: ({for (final t in titles) ?t.levels[level.key]}.toList()
            ..sort(_compareText)),
        ),
    ],
    libraries: [
      for (final e in ref.watch(settingsProvider.select((s) => s.libraries)))
        if (usedLibraries.contains(e.id)) e,
    ],
    modes: [
      for (final m in LibraryMode.values)
        if (usedLibraries.any((id) => libraries[id]?.mode == m)) m,
    ],
    statuses: [
      ...Title.defaultStatuses.where(statuses.contains),
      ...(statuses.difference(Title.defaultStatuses.toSet()).toList()..sort()),
    ],
    owners: ({
      for (final t in titles)
        for (final v in t.versions) ?v.metadata?.owner,
    }.toList()..sort()),
    tags: knownTags(titles),
    missingPlugins: ref.watch(titlesMissingPluginsProvider).isNotEmpty,
    missingMedia: ref.watch(titlesMissingMediaProvider).isNotEmpty,
    noVersion: titles.any(hasNoVersion),
    toAdopt: ref.watch(toAdoptProvider).isNotEmpty,
  );
});

int _compareText(String a, String b) =>
    a.toLowerCase().compareTo(b.toLowerCase());

/// Whether every version of [t] is in the trash.
bool hasNoVersion(Title t) => t.versions.isEmpty && t.trashedVersions > 0;

/// Whether [t] passes [filter].
bool matchesFilter(
  TitleFilter filter,
  Title t, {
  required Library? library,
  required bool missingPlugins,
  required bool missingMedia,
  required bool toAdopt,
}) =>
    filter.levels.entries.every(
      (e) => e.value.isEmpty || e.value.contains(t.levels[e.key]),
    ) &&
    (filter.libraries.isEmpty || filter.libraries.contains(t.libraryId)) &&
    (filter.modes.isEmpty || filter.modes.contains(library?.mode)) &&
    (filter.statuses.isEmpty || filter.statuses.contains(t.status)) &&
    (filter.owners.isEmpty ||
        t.versions.any((v) => filter.owners.contains(v.metadata?.owner))) &&
    (filter.tags.isEmpty ||
        t.tags.any(
          (tag) => filter.tags.any((f) => f.toLowerCase() == tag.toLowerCase()),
        )) &&
    (!filter.missingPlugins || missingPlugins) &&
    (!filter.missingMedia || missingMedia) &&
    (!filter.noVersion || hasNoVersion(t)) &&
    (!filter.toAdopt || toAdopt);

final _titleSearchProvider = Provider<TitleSearch>((ref) {
  final identity = ref.watch(settingsProvider.select((s) => s.identity));
  return TitleSearch(
    ref.watch(titlesProvider),
    memberNames: {identity.memberId: identity.displayName},
  );
});

/// Titles matching the search query and the filters, best first.
final visibleTitlesProvider = Provider<List<Title>>((ref) {
  final navigation = ref.watch(navigationProvider);
  final libraries = ref.watch(indexedLibrariesProvider);
  final missing = ref.watch(titlesMissingPluginsProvider);
  final missingMedia = ref.watch(titlesMissingMediaProvider);
  final toAdopt = {for (final (t, _) in ref.watch(toAdoptProvider)) t.id};
  return [
    for (final t in ref.watch(_titleSearchProvider).search(navigation.query))
      if (matchesFilter(
        navigation.filter,
        t,
        library: libraries[t.libraryId],
        missingPlugins: missing.contains(t.id),
        missingMedia: missingMedia.contains(t.id),
        toAdopt: toAdopt.contains(t.id),
      ))
        t,
  ];
});

/// Issues of all libraries ("To sort", SPEC §5.2, §5.8 step 3): `.RPP`
/// files and folders outside the layout, duplicated version identifiers,
/// unreadable files and orphan node files (#54); sorted by library, kind
/// then path.
final issuesProvider = Provider<List<LibraryIssue>>((ref) {
  ref.watch(indexRevisionProvider);
  return ref.watch(localIndexProvider).issues();
});

/// Where issues are looked up: a library, its root and a path of it.
typedef IssueSite = (LibraryId, RootKind, String);

/// Issues of the project at the path of an [IssueSite] (a version, SPEC
/// §5.8 step 3), in the root it was found in.
final versionIssuesProvider = Provider.family<List<LibraryIssue>, IssueSite>((
  ref,
  site,
) {
  ref.watch(indexRevisionProvider);
  return ref.watch(localIndexProvider).issuesAt(site.$1, site.$2, site.$3);
});

/// Issues of the title candidate whose folder is the path of an
/// [IssueSite]: those of its layout and of its projects.
final titleIssuesProvider = Provider.family<List<LibraryIssue>, IssueSite>((
  ref,
  site,
) {
  ref.watch(indexRevisionProvider);
  return ref
      .watch(localIndexProvider)
      .issuesOfCandidate(site.$1, site.$2, site.$3);
});

/// A root of a library as the "To sort" page shows it (SPEC §5.2, §5.8
/// steps 3 and 4): its entry, the root, its configuration and the last
/// scan of that root (title candidates, files outside any title,
/// unreadable files).
typedef ToSortLibrary = ({
  LibraryEntry entry,
  RootKind source,
  Library library,
  ScanResult scan,
});

/// Whether the "To sort" page shows [candidate] of the root [source]: a
/// candidate with a problem, or, in a repository, a title folder without
/// node file (not a title there until it is organized, SPEC §3.2, #181).
bool shownToSort(RootKind source, ScanCandidate candidate) =>
    !candidate.issues.isEmpty ||
    (source == RootKind.repository && candidate.title == null);

/// Number of items of the "To sort" page: the issues, and the title
/// folders of a repository without node file ([shownToSort]).
final toSortCountProvider = Provider<int>(
  (ref) =>
      ref.watch(issuesProvider).length +
      [
        for (final l in ref.watch(toSortProvider))
          for (final c in l.scan.candidates)
            if (c.issues.isEmpty && shownToSort(l.source, c)) c,
      ].length,
);

/// The roots of the indexed libraries, in the order of the settings, the
/// workspace of a library first, with their last scan ("To sort").
final toSortProvider = Provider<List<ToSortLibrary>>((ref) {
  ref.watch(indexRevisionProvider);
  final index = ref.watch(localIndexProvider);
  final libraries = ref.watch(indexedLibrariesProvider);
  return [
    for (final entry in ref.watch(settingsProvider.select((s) => s.libraries)))
      for (final source in entry.rootKinds)
        if ((libraries[entry.id], index.scanResult(entry.id, source: source))
            case (final library?, final scan?))
          (entry: entry, source: source, library: library, scan: scan),
  ];
});

/// The configured collab libraries whose organization is not finished
/// (`ready` false) and that this member can finish: the application opens
/// their "To sort" page (SPEC §5.8 step 6).
final preparingLibrariesProvider = Provider<Set<LibraryId>>((ref) {
  final libraries = ref.watch(indexedLibrariesProvider);
  final me = ref.watch(settingsProvider.select((s) => s.identity.memberId));
  return {
    for (final entry in ref.watch(settingsProvider.select((s) => s.libraries)))
      if (libraries[entry.id] case final library?)
        if (library.collab?.ready == false && canFixRepository(library, me))
          entry.id,
  };
});

/// Whether the member of this installation may fix the repository of
/// [library] in place: only the member who created a collab library (SPEC
/// §5.8 step 6); a library without `createdBy` has no restriction. The
/// member is the identity of the installation (the
/// per-library identity comes with #108).
bool canFixRepository(Library library, MemberId me) =>
    library.collab?.createdBy == null || library.collab!.createdBy == me;

/// Whether the member of this installation may trash or delete the
/// unsorted files of the titles of library [id] (#180): always without a
/// repository; with one, only the member allowed to fix it
/// ([canFixRepository]), whatever its `ready` state.
final canHandleUnsortedProvider = Provider.family<bool, LibraryId>((ref, id) {
  final entry = ref.watch(settingsProvider.select((s) => s.library(id)));
  final library = ref.watch(indexedLibrariesProvider)[id];
  final me = ref.watch(settingsProvider.select((s) => s.identity.memberId));
  if (entry == null) return false;
  if (entry.repositoryRoot == null) return true;
  return library != null && canFixRepository(library, me);
});

/// Versions without metadata in layout libraries ("To adopt", SPEC §4.2);
/// none of a title of a repository, read only (#181).
final toAdoptProvider = Provider<List<(Title, Version)>>((ref) {
  final libraries = ref.watch(indexedLibrariesProvider);
  return [
    for (final t in ref.watch(titlesProvider))
      if (libraries[t.libraryId]?.isFreeTree == false && !t.isReadOnly)
        for (final v in t.versions)
          if (!v.isAdopted) (t, v),
  ];
});

/// Number of versions to adopt per title id, titles without any left out
/// (SPEC §5.2).
final toAdoptCountsProvider = Provider<Map<NodeId, int>>((ref) {
  final counts = <NodeId, int>{};
  for (final (t, _) in ref.watch(toAdoptProvider)) {
    counts[t.id] = (counts[t.id] ?? 0) + 1;
  }
  return counts;
});

/// Versions sharing a version id (Save As duplicates, SPEC §4.2).
final duplicatesProvider = Provider<Map<VersionId, List<(Title, Version)>>>(
  (ref) => duplicateVersions(ref.watch(titlesProvider)),
);

/// Title shown in the overview (SPEC §5.2); null when closed.
class OverviewNotifier extends Notifier<NodeId?> {
  @override
  NodeId? build() => null;

  /// Shows the overview of [title], or closes it if it already shows it.
  void toggle(NodeId title) => state = state == title ? null : title;

  void show(NodeId title) => state = title;

  void close() => state = null;
}

final overviewProvider = NotifierProvider<OverviewNotifier, NodeId?>(
  OverviewNotifier.new,
);
