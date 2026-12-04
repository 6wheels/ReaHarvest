import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/l10n/app_localizations_en.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/library/title_actions.dart';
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

domain.Title _title({
  bool versions = true,
  RootKind source = RootKind.workspace,
}) => domain.Title(
  id: const NodeId('t'),
  libraryId: _lib,
  path: 'Artist/Song',
  levels: const {'title': 'Song'},
  source: source,
  versions: [
    if (versions)
      Version(
        fileName: 'v1/Song.rpp',
        modified: DateTime(2026, 11, 12),
        size: 1,
        metadata: const VersionMetadata(
          id: VersionId('v'),
          owner: MemberId('me'),
          label: 'take',
        ),
      ),
  ],
);

class _Versions extends VersionActions {
  _Versions(super.ref, {this.fails = false});

  final bool fails;
  final backed = <String>[];

  @override
  Future<void> backup(domain.Title title, Version version) async {
    if (fails) throw StateError('boom');
    backed.add(version.fileName);
  }
}

void main() {
  late _Versions versions;
  late List<String> opened;
  late ProviderContainer container;

  List<(TaskState, String)> notices() => [
    for (final t in container.read(tasksProvider))
      (t.state, t.label(AppLocalizationsEn())),
  ];

  Future<void> pump(
    WidgetTester tester,
    domain.Title title, {
    bool freeTree = false,
    bool fails = false,
    LibraryEntry entry = _entry,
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
              libraries: [entry],
            ),
          ),
          settingsProvider.overrideWith(MemorySettings.new),
          tasksProvider.overrideWith(TasksNotifier.new),
          indexedLibrariesProvider.overrideWithValue({_lib: library}),
          versionActionsProvider.overrideWith(
            (ref) => versions = _Versions(ref, fails: fails),
          ),
          openFolderProvider.overrideWithValue((f) async => opened.add(f)),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(child: TitleActions(title, visible: true)),
          ),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(TitleActions)),
    );
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
  }

  testWidgets('the menu has no status submenu', (tester) async {
    await pump(tester, _title());
    expect(find.text('Change status'), findsNothing);
    expect(find.text('New version'), findsOneWidget);
    expect(find.text('Create a backup point'), findsOneWidget);
    expect(find.text('Show in file explorer'), findsOneWidget);
  });

  testWidgets('New version opens its dialog', (tester) async {
    await pump(tester, _title());
    await tester.tap(find.text('New version'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('Backup point backs up the quick version', (tester) async {
    await pump(tester, _title());
    await tester.tap(find.text('Create a backup point'));
    await tester.pumpAndSettle();
    expect(versions.backed, ['v1/Song.rpp']);
    expect(notices(), [(TaskState.done, 'Backup point created')]);
  });

  testWidgets('Backup point reports a failure', (tester) async {
    await pump(tester, _title(), fails: true);
    await tester.tap(find.text('Create a backup point'));
    await tester.pumpAndSettle();
    expect(versions.backed, isEmpty);
    expect(notices().single.$1, TaskState.failed);
  });

  testWidgets('Show in the file explorer opens the title folder', (
    tester,
  ) async {
    await pump(tester, _title());
    await tester.tap(find.text('Show in file explorer'));
    await tester.pumpAndSettle();
    expect(opened, [
      p.joinAll(['/music/Band', 'Artist', 'Song']),
    ]);
  });

  testWidgets('a title without version has no backup point', (tester) async {
    await pump(tester, _title(versions: false));
    expect(find.text('New version'), findsOneWidget);
    expect(find.text('Create a backup point'), findsNothing);
  });

  testWidgets('a free tree title only shows the folder', (tester) async {
    await pump(tester, _title(), freeTree: true);
    expect(find.text('New version'), findsNothing);
    expect(find.text('Create a backup point'), findsNothing);
    expect(find.text('Show in file explorer'), findsOneWidget);
  });

  testWidgets('a title of the repository offers no action that writes', (
    tester,
  ) async {
    await pump(
      tester,
      _title(source: RootKind.repository),
      entry: const LibraryEntry(
        id: _lib,
        displayName: 'Band',
        workspaceRoot: '/music/Band',
        repositoryRoot: '/drive/Band',
      ),
    );
    expect(find.byTooltip('Open in REAPER'), findsNothing);
    expect(find.text('New version'), findsNothing);
    expect(find.text('Create a backup point'), findsNothing);
    await tester.tap(find.text('Show in file explorer'));
    await tester.pumpAndSettle();
    expect(opened, [
      p.joinAll(['/drive/Band', 'Artist', 'Song']),
    ]);
  });
}
