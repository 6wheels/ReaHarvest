import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';

import 'navigation.dart';
import 'providers.dart';

/// Statistics of the library [id], or of all libraries when null (SPEC
/// §5.2), computed from the index and the plugin caches already loaded. The
/// files of a library root are read once, then grouped by title.
final statisticsProvider = Provider.family<LibraryStatistics, LibraryId?>((
  ref,
  id,
) {
  ref.watch(indexRevisionProvider);
  final index = ref.watch(localIndexProvider);
  final cache = ref.watch(pluginCacheProvider).value;
  final configured = ref.watch(
    settingsProvider.select((s) => [for (final l in s.libraries) l.id]),
  );
  final titles = [
    for (final t in ref.watch(titlesProvider))
      if (id == null || t.libraryId == id) t,
  ];
  final byRoot = <(LibraryId, RootKind), Map<String, List<IndexedFile>>>{};
  return LibraryStatistics(
    titles,
    libraries: id == null ? configured : [id],
    filesOf: (t) =>
        (byRoot[(t.libraryId, t.source)] ??= filesByTitlePath(
          titles.where(
            (o) => o.libraryId == t.libraryId && o.source == t.source,
          ),
          index.files(t.libraryId, source: t.source),
        ))[t.path] ??
        const [],
    isMissing: cache == null ? null : (p) => pluginMissing(cache, p),
  );
});
