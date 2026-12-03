import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest_reaper/reaharvest_reaper.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/statistics.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/statistics/statistics_page.dart';
import 'package:reaharvest/ui/statistics/statistics_view.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import 'helpers.dart';
import 'library_env.dart';

const _band = LibraryEntry(
  id: LibraryId('band'),
  displayName: 'Band',
  workspaceRoot: '/music/Band',
);
const _archive = LibraryEntry(
  id: LibraryId('archive'),
  displayName: 'Archive',
  workspaceRoot: '/music/Archive',
);
const _reverb = PluginRef(
  kind: 'VST3',
  name: 'Fancy Reverb',
  identifier: 'FancyReverb.vst3',
);

Title _title(LibraryEntry library, String name, int size) => Title(
  id: NodeId('${library.id}/$name'),
  libraryId: library.id,
  path: name,
  levels: {'title': name},
  versionStatuses: const {'v': 'mixing'},
  versions: [
    Version(
      fileName: '$name/$name.RPP',
      modified: DateTime(2026),
      size: size,
      folder: name,
      sizes: {SizeCategory.project: size},
      itemCount: 5,
      plugins: const [_reverb],
      metadata: const VersionMetadata(id: VersionId('v')),
    ),
  ],
);

final _titles = [
  _title(_band, 'Slow Tide', 300),
  _title(_archive, 'Copper Sky', 100),
];

LibraryStatistics _stats(Iterable<Title> titles, {bool missing = true}) =>
    LibraryStatistics(
      titles,
      filesOf: (t) => [
        (
          path: '${t.path}/Assets/score.pdf',
          stamp: (size: 50, modified: DateTime(2026)),
          hash: null,
        ),
      ],
      isMissing: missing ? (_) => true : null,
    );

Widget _app(Widget home) => ProviderScope(
  child: MaterialApp(
    theme: buildTheme(Brightness.dark),
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  ),
);

void main() {
  group('statisticsProvider', () {
    setUpLibraryEnv();

    test('counts the titles of a library from the index and plugins', () async {
      final scope = ProviderContainer(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            AppSettings(
              identity: const LocalIdentity(MemberId('M'), 'Alice'),
              libraries: const [_band, _archive],
            ),
          ),
          settingsProvider.overrideWith(MemorySettings.new),
          titlesProvider.overrideWithValue(_titles),
          localIndexProvider.overrideWithValue(index),
          pluginCacheProvider.overrideWith(
            (ref) async => PluginCache.parse(vstIni: const [], jsIni: null),
          ),
        ],
      );
      addTearDown(scope.dispose);
      // Before the plugin caches are read, no plugin is missing.
      expect(scope.read(statisticsProvider(null)).missingPlugins, isEmpty);
      await scope.read(pluginCacheProvider.future);
      final all = scope.read(statisticsProvider(null));
      expect(all.titles, 2);
      expect(all.missingPlugins.single.plugin, _reverb);
      expect(scope.read(statisticsProvider(_band.id)).titles, 1);
      // Every configured library has its row, titles or not.
      expect(
        all.libraries.map((l) => l.library),
        containsAll([_band.id, _archive.id]),
      );
      expect(scope.read(statisticsProvider(_band.id)).libraries, hasLength(1));
    });
  });

  testWidgets('shows every section with the figures', (tester) async {
    tester.view
      ..physicalSize = const Size(900, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final opened = <NodeId>[];
    var filtered = 0;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: StatisticsView(
            stats: _stats(_titles),
            libraries: const {
              LibraryId('band'): (name: 'Band', mode: LibraryMode.local),
              LibraryId('archive'): (name: 'Archive', mode: null),
            },
            onOpenTitle: opened.add,
            onMissingPlugins: () => filtered++,
          ),
        ),
      ),
    );
    for (final heading in [
      'OVERVIEW',
      'LIBRARIES',
      'STATUSES',
      'LARGEST',
      'MISSING PLUGINS',
    ]) {
      expect(find.text(heading), findsOne);
    }
    expect(find.text('500 B'), findsAtLeast(1));
    expect(find.text('Band · Local'), findsOne);
    expect(find.text('Archive'), findsOne);
    expect(find.text('Fancy Reverb'), findsOne);
    expect(find.text('2 titles'), findsAtLeast(1));
    expect(find.text('No status'), findsOne);

    await tester.tap(find.text('Slow Tide · Slow Tide').first);
    expect(opened, [const NodeId('band/Slow Tide')]);
    await tester.tap(find.text('Most versions · Slow Tide').first);
    await tester.tap(find.text('Most versions · Slow Tide').last);
    await tester.tap(find.text('Most items (latest version) · Slow Tide'));
    await tester.tap(find.text('score.pdf · Slow Tide'));
    expect(opened, hasLength(5));
    await tester.tap(find.text('SHOW THE TITLES'));
    expect(filtered, 1);
  });

  testWidgets('has no libraries section in one library, nor plugin link', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(900, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: StatisticsView(
            stats: _stats(_titles.take(1), missing: false),
            onOpenTitle: (_) {},
            onMissingPlugins: () {},
          ),
        ),
      ),
    );
    expect(find.text('LIBRARIES'), findsNothing);
    expect(find.text('No missing plugin.'), findsOne);
    expect(find.text('SHOW THE TITLES'), findsNothing);
  });

  testWidgets('says when there is nothing to count', (tester) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: StatisticsView(
            stats: _stats(const []),
            onOpenTitle: (_) {},
            onMissingPlugins: () {},
          ),
        ),
      ),
    );
    expect(find.text('No title to count yet.'), findsOne);
  });

  testWidgets('the page picks the scope and applies the plugin filter', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(900, 3000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scopes = <LibraryId?>[];
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(
            identity: const LocalIdentity(MemberId('M'), 'Alice'),
            libraries: const [_band, _archive],
          ),
        ),
        settingsProvider.overrideWith(MemorySettings.new),
        indexedLibrariesProvider.overrideWithValue({
          _band.id: Library(
            id: _band.id,
            mode: LibraryMode.local,
            layout: Layout.classic(),
          ),
        }),
        statisticsProvider.overrideWith((ref, id) {
          scopes.add(id);
          return _stats(_titles.where((t) => id == null || t.libraryId == id));
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => openStatistics(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('All libraries'), findsOne);
    expect(find.text('LIBRARIES'), findsOne);
    expect(scopes.last, isNull);

    await tester.tap(find.text('All libraries'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Archive'));
    await tester.pumpAndSettle();
    expect(scopes.last, _archive.id);
    expect(find.text('LIBRARIES'), findsNothing);

    await tester.tap(find.text('SHOW THE TITLES'));
    await tester.pumpAndSettle();
    final filter = container.read(navigationProvider).filter;
    expect(filter.missingPlugins, isTrue);
    expect(filter.libraries, {_archive.id});
    expect(find.text('open'), findsOne);

    // All libraries: a library filter set before is lifted.
    container
        .read(navigationProvider.notifier)
        .setFilter(TitleFilter(libraries: {_band.id}));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SHOW THE TITLES'));
    await tester.pumpAndSettle();
    final all = container.read(navigationProvider).filter;
    expect(all.missingPlugins, isTrue);
    expect(all.libraries, isEmpty);
  });
}
