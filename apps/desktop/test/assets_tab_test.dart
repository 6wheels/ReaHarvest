import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:path/path.dart' as p;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/title_detail/title_detail_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart' as domain;
import 'package:reaharvest_domain/reaharvest_domain.dart' hide Title;
import 'package:reaharvest_library/reaharvest_library.dart';

import 'helpers.dart';

const _lib = LibraryId('l');

const _entry = LibraryEntry(
  id: _lib,
  displayName: 'Band',
  workspaceRoot: '/music/Band',
);

final _title = domain.Title(
  id: const NodeId('t'),
  libraryId: _lib,
  path: 'Artist/Song',
  levels: const {'title': 'Song'},
  source: RootKind.workspace,
  versions: const [],
);

final _assetsFolder = p.joinAll(['/music/Band', 'Artist', 'Song', 'Assets']);

void main() {
  late List<String> opened;

  Future<void> pump(
    WidgetTester tester, {
    bool freeTree = false,
    bool present = true,
  }) async {
    opened = [];
    final library = Library(
      id: _lib,
      mode: LibraryMode.local,
      layout: freeTree ? null : Layout.classic(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            AppSettings(
              identity: const LocalIdentity(MemberId('me'), 'Sam'),
              libraries: const [_entry],
            ),
          ),
          settingsProvider.overrideWith(MemorySettings.new),
          tasksProvider.overrideWith(TasksNotifier.new),
          titlesProvider.overrideWithValue([_title]),
          indexedLibrariesProvider.overrideWithValue({_lib: library}),
          unsortedProvider.overrideWith((ref, id) async => const []),
          trashProvider.overrideWith((ref, id) async => const []),
          assetsPresentProvider.overrideWith((ref, id) async => present),
          titleIssuesProvider.overrideWith((ref, site) => const []),
          openFolderProvider.overrideWithValue((f) async => opened.add(f)),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const TitleDetailPage(NodeId('t')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the Assets tab follows the trash in a layout library', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('ASSETS'), findsOneWidget);
    final labels = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .toList();
    expect(labels.indexOf('TRASH') + 1, labels.indexOf('ASSETS'));
  });

  testWidgets('the Assets tab is hidden in a free tree library', (
    tester,
  ) async {
    await pump(tester, freeTree: true);
    expect(find.text('ASSETS'), findsNothing);
  });

  testWidgets('the button opens the Assets folder of the title', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('ASSETS'));
    await tester.pumpAndSettle();
    expect(find.text('No assets yet.'), findsNothing);
    await tester.tap(
      find.widgetWithText(OutlinedButton, 'Open the Assets folder'),
    );
    await tester.pumpAndSettle();
    expect(opened, [_assetsFolder]);
  });

  testWidgets('says there is no asset when the folder is missing', (
    tester,
  ) async {
    await pump(tester, present: false);
    await tester.tap(find.text('ASSETS'));
    await tester.pumpAndSettle();
    expect(find.text('No assets yet.'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Open the Assets folder'),
      findsNothing,
    );
    expect(opened, isEmpty);
  });
}
