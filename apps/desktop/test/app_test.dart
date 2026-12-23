import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/app.dart';
import 'package:reaharvest/demo_titles.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/library_catalog.dart';
import 'package:reaharvest/state/library_scans.dart';
import 'package:reaharvest/state/migration_actions.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/pickers.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/state/reaper_actions.dart';
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest/ui/shell/aurora.dart';
import 'package:reaharvest/ui/library_setup/first_run_wizard.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/library_setup/library_form.dart';
import 'package:reaharvest/ui/library_setup/known_values_editor.dart';
import 'package:reaharvest/ui/library/library_page.dart';
import 'package:reaharvest/ui/common/labels.dart';
import 'package:reaharvest/ui/library/overview.dart';
import 'package:reaharvest/ui/settings/about_page.dart';
import 'package:reaharvest/ui/shell/status_trail.dart';
import 'package:reaharvest/ui/library/title_actions.dart';
import 'package:reaharvest/ui/to_sort/to_sort_page.dart';
import 'package:reaharvest/ui/library/title_card.dart';
import 'package:reaharvest/ui/library/title_row.dart';
import 'package:reaharvest/ui/title_detail/title_detail_page.dart';
import 'package:reaharvest/ui/title_detail/version_list_item.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_reaper/reaharvest_reaper.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'helpers.dart';

/// Pickers answering with fixed paths.
class FakePickers extends Pickers {
  const FakePickers();

  @override
  Future<String?> folder({String? initial}) async => '/music/Band';

  @override
  Future<String?> reaperExecutable() async => '/apps/reaper';
}

/// Library found in any chosen folder.
Library? existingLibrary;

/// Whether the folder picked in the library form holds projects.
var existingProjects = false;

/// Outcome of opening a backup: a bool, or an error thrown.
Object backupOpening = true;

/// Folders opened in the file manager.
final openedFolders = <String>[];
final revealed = <String>[];

/// When set, adopt and addVersion of the fake service wait for it (spinners).
Completer<void>? pending;

/// When set, the known values discovery of the library form waits for it.
Completer<void>? discovery;

/// Gates of the next known values requests, one per request, in order.
final prefillGates = <Completer<void>>[];

/// Library catalog recording calls, without file system access.
class FakeLibraryCatalog extends LibraryCatalog {
  FakeLibraryCatalog(super.ref);

  final added = <(String, String, Layout?)>[];
  final removed = <LibraryId>[];

  /// Known values given to addLocal or setKnownValues.
  List<KnownValue>? knownValues;

  /// Members returned by membersOf, then given to setMembers.
  List<Member> members = const [];

  @override
  Future<Library?> existing(String folder) async {
    await discovery?.future;
    return existingLibrary;
  }

  @override
  Future<bool> hasProjects(String folder) async => existingProjects;

  @override
  Future<List<KnownValue>> prefillKnownValues(
    String folder,
    Layout layout,
  ) async {
    await discovery?.future;
    if (prefillGates.isNotEmpty) await prefillGates.removeAt(0).future;
    return const [
      KnownValue('Band', [KnownValue('First album')]),
    ];
  }

  @override
  Future<({List<KnownValue> values, Set<String> used})> knownValuesOf(
    LibraryEntry entry,
  ) async => (
    values: const [
      KnownValue('Band', [KnownValue('First album'), KnownValue('Live')]),
    ],
    used: {'Band', 'Band/First album'},
  );

  @override
  Future<List<Member>> membersOf(LibraryEntry entry) async => members;

  @override
  Future<void> setMembers(LibraryEntry entry, List<Member> members) async =>
      this.members = members;

  @override
  Future<void> setKnownValues(
    LibraryEntry entry,
    List<KnownValue> values, {
    required List<KnownValue> read,
  }) async => knownValues = values;

  @override
  Future<void> addLocal({
    required String folder,
    required String displayName,
    required Layout? layout,
    List<KnownValue> knownValues = const [],
  }) async {
    added.add((folder, displayName, layout));
    this.knownValues = knownValues;
    final entry = LibraryEntry(
      id: LibraryId.generate(),
      displayName: displayName,
      workspaceRoot: folder,
    );
    await ref
        .read(settingsProvider.notifier)
        .change((s) => s.addLibrary(entry));
  }

  final organized = <String>[];

  @override
  Future<OrganizeProblem?> checkOrganizeFolders(
    String repository,
    String? workspace,
  ) async => null;

  @override
  Future<LibraryEntry> organize({
    required String displayName,
    required String repository,
    required String workspace,
    required Layout layout,
    required List<KnownValue> knownValues,
    required List<Member> members,
    required MemberId creator,
  }) async {
    organized.add(displayName);
    final entry = LibraryEntry(
      id: LibraryId.generate(),
      displayName: displayName,
      workspaceRoot: workspace,
      repositoryRoot: repository,
    );
    await ref
        .read(settingsProvider.notifier)
        .change((s) => s.addLibrary(entry));
    return entry;
  }

  @override
  Future<void> remove(LibraryId id) async {
    removed.add(id);
    await ref
        .read(settingsProvider.notifier)
        .change((s) => s.removeLibrary(id));
  }
}

/// Version actions recording calls, without file system access.
/// File name returned by [FakeVersionActions.addVersion]; the name given when
/// null.
String? createdFile;

class FakeVersionActions extends VersionActions {
  FakeVersionActions(super.ref);

  final adopted = <(String, String)>[];
  final adoptedOwners = <MemberId?>[];
  final separated = <String>[];
  final rendered = <String>[];
  final created = <(String, String, String?)>[];
  final edited = <(String, String, String)>[];
  final statuses = <(String, String?)>[];
  final tagged = <String>[];
  final trashed = <String>[];
  final keptOnly = <String>[];
  final purged = <List<String>>[];
  final restored = <String>[];
  final moved = <(String, String)>[];

  @override
  Future<void> moveTo(Title title, String target) async {
    await pending?.future;
    moved.add((title.path, target));
  }

  @override
  Future<void> restore(Title title, Version version, Backup backup) async =>
      restored.add(version.fileName);

  @override
  Future<String> addVersion(
    Title title,
    String name,
    String label, {
    Version? source,
    String? template,
  }) async {
    await pending?.future;
    created.add((name, label, source?.fileName));
    return createdFile ?? 'Versions/$name/$name.RPP';
  }

  @override
  Future<String> editVersion(
    Title title,
    Version version, {
    required String name,
    required String label,
  }) async {
    edited.add((version.fileName, name, label));
    return 'Versions/$name/$name.RPP';
  }

  @override
  Future<void> setStatusOf(
    Title title,
    Version version,
    String? status,
  ) async => statuses.add((version.fileName, status));

  @override
  Future<void> addTag(Title title, String tag) async => tagged.add('+$tag');

  @override
  Future<void> removeTag(Title title, String tag) async => tagged.add('-$tag');

  @override
  Future<void> trashVersion(Title title, Version version) async =>
      trashed.add(version.fileName);

  @override
  Future<void> keepOnly(Title title, List<Version> keep) async =>
      keptOnly.addAll(keep.map((v) => v.fileName));

  @override
  Future<void> purge(Title title, List<String> paths) async =>
      purged.add(paths);

  @override
  Future<void> adopt(
    Title title,
    Version version,
    String label, {
    MemberId? owner,
  }) async {
    await pending?.future;
    adopted.add((version.fileName, label));
    adoptedOwners.add(owner);
  }

  @override
  Future<void> separateDuplicate(Title title, Version version) async =>
      separated.add(version.fileName);

  @override
  Future<void> renderIntoRenders(Title title, Version version) async =>
      rendered.add(version.fileName);
}

/// Migration actions recording calls, without file system access.
class FakeMigrationActions extends MigrationActions {
  FakeMigrationActions(super.ref);

  final fixed = <(LibraryId, List<MigrationFix>)>[];

  @override
  PlanPreview preview(
    LibraryId library,
    List<MigrationFix> fixes, {
    RootKind source = RootKind.workspace,
    void Function(PreviewProgress progress)? onProgress,
  }) => (
    plans: Future.value({
      for (final f in fixes)
        f.path: (operations: const <MediaOperation>[], blocked: const Report()),
    }),
    cancel: () async {},
  );

  @override
  Future<Report?> fix(
    LibraryId library,
    List<MigrationFix> fixes, {
    RootKind source = RootKind.workspace,
  }) async {
    fixed.add((library, fixes));
    return const Report();
  }
}

/// REAPER actions recording calls, without launching REAPER.
class FakeReaperActions extends ReaperActions {
  FakeReaperActions(super.ref);

  final opened = <String>[];

  @override
  Future<bool> openBackup(Title title, Backup backup) async {
    if (backupOpening case final Error error) throw error;
    return backupOpening as bool;
  }

  @override
  Future<bool> openVersion(Title title, Version version) async {
    opened.add(version.fileName);
    return true;
  }
}

Future<void> choose(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pump();
  await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
  await tester.pumpAndSettle();
}

void main() {
  /// A button label hidden behind its busy light.
  final busyLabel = find.byWidgetPredicate((w) => w is BusyLabel && w.busy);

  late MemorySettings settings;
  late FakeLibraryCatalog catalog;
  late FakeVersionActions versions;
  late FakeMigrationActions migration;
  late FakeReaperActions reaper;

  const band = LibraryEntry(
    id: LibraryId('L1'),
    displayName: 'Band',
    workspaceRoot: '/music/Old',
  );

  Future<void> pumpApp(
    WidgetTester tester, {
    List<Title> titles = const [],
    bool reaperRunning = false,
    ValueNotifier<bool>? reaperOpen,
    NavigationSettings navigation = const NavigationSettings(),
    String language = 'en',
    List<LibraryIssue> issues = const [],
    List<LibraryIssue> versionIssues = const [],
    List<LibraryIssue> titleIssues = const [],
    List<ToSortLibrary> toSort = const [],
    List<LibraryEntry> configured = const [band],
    Map<LibraryId, Library>? indexed,
    Map<String, List<Backup>> history = const {},
    PeaksPreference? peaks = const PeaksPreference(
      altPeaks: true,
      altPeaksPath: '/peaks',
    ),
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    settings = MemorySettings();
    existingLibrary = null;
    revealed.clear();
    pending = null;
    discovery = null;
    prefillGates.clear();
    existingProjects = false;
    backupOpening = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            AppSettings(
              identity: const LocalIdentity(MemberId('M'), 'Alice'),
              language: language,
              libraries: configured,
              navigation: navigation,
            ),
          ),
          settingsProvider.overrideWith(() => settings),
          titlesProvider.overrideWithValue(titles),
          indexedLibrariesProvider.overrideWithValue(
            indexed ?? {demoLibrary.id: demoLibrary},
          ),
          issuesProvider.overrideWithValue(issues),
          versionIssuesProvider.overrideWith(
            (ref, site) => [
              for (final i in versionIssues)
                if (i.item.path == site.$3) i,
            ],
          ),
          titleIssuesProvider.overrideWith((ref, site) => titleIssues),
          toSortProvider.overrideWithValue(toSort),
          titleFiguresProvider.overrideWith(
            (ref, title) => figuresOf(title, const []),
          ),
          historyProvider.overrideWith(
            (ref, key) async => history[key.$2] ?? const [],
          ),
          trashProvider.overrideWith(
            (ref, id) async => [
              StorageEntry(
                path: 'Sample Artist/Album 2/Midnight Ferry/.trash/old take',
                isDirectory: true,
                size: 3 * 1024 * 1024,
                modified: DateTime(2026, 11, 1),
              ),
              StorageEntry(
                path: 'Sample Artist/Album 2/Midnight Ferry/.trash/score.pdf',
                isDirectory: false,
                size: 2048,
                modified: DateTime(2026, 11, 1),
              ),
            ],
          ),
          projectTemplatesProvider.overrideWith((ref, id) async => const []),
          pluginCacheProvider.overrideWith((ref) async => null),
          reaperStatusProvider.overrideWithValue(
            () async => reaperStatus(reaperOpen?.value ?? reaperRunning),
          ),
          logFolderProvider.overrideWithValue('/data/logs'),
          openFolderProvider.overrideWithValue(
            (folder) async => openedFolders.add(folder),
          ),
          fileRevealerProvider.overrideWithValue(
            (file) async => revealed.add(file),
          ),
          libraryCatalogProvider.overrideWith(
            (ref) => catalog = FakeLibraryCatalog(ref),
          ),
          versionActionsProvider.overrideWith(
            (ref) => versions = FakeVersionActions(ref),
          ),
          migrationActionsProvider.overrideWith(
            (ref) => migration = FakeMigrationActions(ref),
          ),
          reaperActionsProvider.overrideWith(
            (ref) => reaper = FakeReaperActions(ref),
          ),
          pickersProvider.overrideWithValue(const FakePickers()),
          detectedReaperProvider.overrideWith(
            (ref) async => '/detected/reaper',
          ),
          defaultReaperResourcesProvider.overrideWithValue('/resources'),
          peaksPreferenceProvider.overrideWith((ref) async => peaks),
        ],
        child: const ReaHarvestApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Library collabLibrary({
    required bool ready,
    MemberId? createdBy = const MemberId('M'),
  }) => Library(
    id: band.id,
    mode: LibraryMode.collab,
    layout: Layout.classic(),
    collab: CollabSettings(
      groupId: GroupId('G'),
      createdBy: createdBy,
      ready: ready,
    ),
  );

  testWidgets('opens "To sort" while a collab library is being organized', (
    tester,
  ) async {
    await pumpApp(tester, indexed: {band.id: collabLibrary(ready: false)});
    expect(find.byType(ToSortPage), findsOneWidget);
  });

  testWidgets('does not open "To sort" for a member who is not the creator', (
    tester,
  ) async {
    await pumpApp(
      tester,
      indexed: {
        band.id: collabLibrary(
          ready: false,
          createdBy: const MemberId('someone-else'),
        ),
      },
    );
    expect(find.byType(ToSortPage), findsNothing);
  });

  testWidgets('opens "To sort" once for several triggers', (tester) async {
    await pumpApp(tester, indexed: {band.id: collabLibrary(ready: false)});
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final notifier = ProviderScope.containerOf(
      tester.element(find.byType(LibraryPage)),
    ).read(navigationProvider.notifier);
    // Two selections in the same frame.
    notifier.setFilter(const TitleFilter());
    notifier.setFilter(TitleFilter(libraries: {band.id}));
    notifier.setFilter(const TitleFilter());
    notifier.setFilter(TitleFilter(libraries: {band.id}));
    await tester.pumpAndSettle();
    expect(find.byType(ToSortPage), findsOneWidget);
  });

  testWidgets('does not open "To sort" once the library is ready', (
    tester,
  ) async {
    await pumpApp(tester, indexed: {band.id: collabLibrary(ready: true)});
    expect(find.byType(ToSortPage), findsNothing);
  });

  testWidgets('opens "To sort" again when the library is selected', (
    tester,
  ) async {
    await pumpApp(tester, indexed: {band.id: collabLibrary(ready: false)});
    // Back to the main view, then the library is selected in the filter.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final back = find.byTooltip('Back');
    if (back.evaluate().isNotEmpty) {
      await tester.tap(back.first);
      await tester.pumpAndSettle();
    }
    expect(find.byType(ToSortPage), findsNothing);
    ProviderScope.containerOf(tester.element(find.byType(LibraryPage)))
        .read(navigationProvider.notifier)
        .setFilter(TitleFilter(libraries: {band.id}));
    await tester.pumpAndSettle();
    expect(find.byType(ToSortPage), findsOneWidget);
  });

  testWidgets('shows the empty state without titles', (tester) async {
    await pumpApp(tester);
    expect(find.text('Your library is empty'), findsOneWidget);
    expect(find.byType(TitleCard), findsNothing);
  });

  testWidgets('shows title cards and filters them by search', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    expect(find.byType(TitleCard), findsWidgets);
    expect(find.text('Northern Lights'), findsOneWidget);
    expect(find.text('MIXING'), findsWidgets);

    await tester.enterText(find.byType(TextField), 'tide');
    await tester.pumpAndSettle();
    expect(find.byType(TitleCard), findsOneWidget);
    expect(find.text('Slow Tide'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('No title matches “zzzz”'), findsOneWidget);

    // The button clears the search, and so does Escape.
    await tester.tap(find.byTooltip('Clear the search (Esc)'));
    await tester.pumpAndSettle();
    expect(find.text('Northern Lights'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'tide');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Northern Lights'), findsOneWidget);
  });

  group('search shortcuts', () {
    final midnight = demoTitles()
        .where((t) => t.path.contains('Midnight Ferry'))
        .single;
    Title withoutVersions(Title t) => Title(
      id: t.id,
      libraryId: t.libraryId,
      path: t.path,
      levels: t.levels,
      versions: const [],
    );

    // Reads the REAPER fake of this test: the providers are built lazily.
    Future<void> pumpLibrary(
      WidgetTester tester, {
      required List<Title> titles,
    }) async {
      await pumpApp(tester, titles: titles);
      ProviderScope.containerOf(tester.element(find.byType(LibraryPage)))
          .read(reaperActionsProvider);
    }

    Future<void> ctrlEnter(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    testWidgets('Enter opens the detail of the only title found', (
      tester,
    ) async {
      await pumpLibrary(tester, titles: demoTitles());
      await tester.enterText(find.byType(TextField), 'Midnight');
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byType(TitleDetailPage), findsOneWidget);
    });

    testWidgets('Ctrl+Enter opens the only title found in REAPER', (
      tester,
    ) async {
      await pumpLibrary(tester, titles: demoTitles());
      await tester.enterText(find.byType(TextField), 'Midnight');
      await tester.pumpAndSettle();
      await ctrlEnter(tester);
      expect(reaper.opened, hasLength(1));
      expect(find.byType(TitleDetailPage), findsNothing);
    });

    testWidgets('with zero or several results the shortcuts do nothing', (
      tester,
    ) async {
      await pumpLibrary(tester, titles: demoTitles());
      await tester.enterText(find.byType(TextField), 'zzzz');
      await tester.pumpAndSettle();
      await ctrlEnter(tester);
      expect(reaper.opened, isEmpty);
      expect(find.textContaining('Enter: open the detail'), findsNothing);

      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await ctrlEnter(tester);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(reaper.opened, isEmpty);
      expect(find.byType(TitleDetailPage), findsNothing);
      expect(find.textContaining('Enter: open the detail'), findsNothing);
    });

    testWidgets('the hint shows the shortcuts of the only title found', (
      tester,
    ) async {
      await pumpLibrary(tester, titles: [midnight]);
      await tester.enterText(find.byType(TextField), 'Midnight');
      await tester.pumpAndSettle();
      expect(
        find.text('Enter: open the detail · Ctrl+Enter: open in REAPER'),
        findsOneWidget,
      );

      await pumpLibrary(tester, titles: [withoutVersions(midnight)]);
      await tester.enterText(find.byType(TextField), 'Midnight');
      await tester.pumpAndSettle();
      expect(find.text('Enter: open the detail'), findsOneWidget);

      await pumpLibrary(tester, titles: demoTitles());
      await tester.enterText(find.byType(TextField), 'Album 1');
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter: open the detail'), findsNothing);
    });

    testWidgets(
      'with an empty search, one title shows no hint and no shortcut',
      (tester) async {
        await pumpLibrary(tester, titles: [midnight]);
        expect(find.textContaining('Enter: open the detail'), findsNothing);
        await ctrlEnter(tester);
        expect(reaper.opened, isEmpty);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.byType(TitleDetailPage), findsNothing);
      },
    );

    testWidgets(
      'with several results Enter opens the detail of the overview title',
      (tester) async {
        await pumpLibrary(tester, titles: demoTitles());
        final container = ProviderScope.containerOf(
          tester.element(find.byType(LibraryPage)),
        );
        container.read(overviewProvider.notifier).toggle(midnight.id);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Album 1');
        await tester.pumpAndSettle();
        expect(container.read(visibleTitlesProvider).length, greaterThan(1));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(find.byType(TitleDetailPage), findsOneWidget);
        expect(reaper.opened, isEmpty);
      },
    );

    testWidgets('on macOS the shortcut is Cmd+Enter', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await pumpLibrary(tester, titles: [midnight]);
      await tester.enterText(find.byType(TextField), 'Midnight');
      await tester.pumpAndSettle();
      expect(
        find.text('Enter: open the detail · ⌘+Enter: open in REAPER'),
        findsOneWidget,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      expect(reaper.opened, hasLength(1));
    });
  });

  testWidgets('settings popup changes and saves the theme', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(settings.saved.last.theme, ThemePreference.dark);
    await tester.tap(find.byTooltip('Violet'));
    await tester.pumpAndSettle();
    expect(settings.saved.last.accent, AccentPreference.violet);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);

    // Text size: from 75 % to 150 %.
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect((slider.min, slider.max, slider.divisions), (0.75, 1.5, 15));

    // The log folder, on the System page, opens in the file manager.
    await tester.tap(find.text('System').first);
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsNothing);
    openedFolders.clear();
    await tester.ensureVisible(find.text('/data/logs'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Open'));
    expect(openedFolders, ['/data/logs']);

    // Profile and About pages.
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Alice'), findsOneWidget);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text(appVersion), findsOneWidget);
    await tester.tap(find.text('Show the licenses'));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('ReaHarvest'), findsWidgets);
    final dialog = tester.getSize(find.byType(LicensePage));
    expect(dialog.width, lessThan(820));
    expect(dialog.height, lessThan(560));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsNothing);
    expect(find.text('ABOUT'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('ABOUT'), findsNothing);
  });

  testWidgets('first run wizard sets name, library and REAPER', (tester) async {
    await pumpApp(
      tester,
      configured: const [],
      peaks: const PeaksPreference(altPeaks: false, altPeaksPath: null),
    );
    expect(find.byType(FirstRunWizard), findsOneWidget);
    expect(find.text('STEP 1 OF 3'), findsOneWidget);
    expect(find.byType(ReaHarvestLogo), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Bob');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(settings.saved.last.identity.displayName, 'Bob');
    await choose(tester, 'Create a new library');
    expect(find.text('Your first library'), findsOneWidget);
    expect(find.text('Artist / Album / Title'), findsOneWidget);

    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Film-oriented'));
    await tester.ensureVisible(find.text('Create library'));
    await tester.tap(find.text('Create library'));
    await tester.pumpAndSettle();
    final (folder, name, layout) = catalog.added.single;
    expect((folder, name), ('/music/Band', 'Band'));
    expect(layout!.levels.first.key, 'project');

    expect(find.text('STEP 3 OF 3'), findsOneWidget);
    expect(find.text('/detected/reaper'), findsOneWidget);
    expect(find.text('/resources'), findsOneWidget);
    expect(find.textContaining('alternate path'), findsOneWidget);
    await tester.tap(find.text('Choose…').first);
    await tester.pumpAndSettle();
    expect(settings.saved.last.reaperExecutable, '/apps/reaper');
    await tester.tap(find.byTooltip('Reset to default'));
    await tester.pumpAndSettle();
    expect(settings.saved.last.reaperExecutable, isNull);

    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.byType(FirstRunWizard), findsNothing);
    expect(find.text('Your library is empty'), findsOneWidget);
  });

  testWidgets('first run wizard offers to organize a collaboration folder', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Organize a collaboration folder');
    expect(find.text('Name of the library'), findsOneWidget);
    expect(find.text('STEP 1 OF 5'), findsOneWidget);

    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Your first library'), findsOneWidget);
  });

  testWidgets('first run wizard choice step keeps its choice with Back', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('STEP 2 OF 3'), findsOneWidget);
    // Joining is shown but disabled; nothing is chosen at first.
    expect(find.textContaining('Coming soon'), findsOneWidget);
    Finder continueButton() => find.widgetWithText(FilledButton, 'Continue');
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);
    await tester.tap(find.text("Join my band's library"));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNull);

    await tester.tap(find.text('Create a new library'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNotNull);
    await tester.tap(continueButton());
    await tester.pumpAndSettle();
    expect(find.byType(LibraryForm), findsOneWidget);

    // Back returns to the choice, still checked.
    await tester.ensureVisible(find.text('Back'));
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryForm), findsNothing);
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNotNull);

    await tester.tap(find.text('Organize a collaboration folder'));
    await tester.pumpAndSettle();
    await tester.tap(continueButton());
    await tester.pumpAndSettle();
    expect(find.text('Name of the library'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Name of the library'), findsNothing);
    expect(tester.widget<FilledButton>(continueButton()).onPressed, isNotNull);

    // Back from the choice returns to the name.
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('STEP 1 OF 3'), findsOneWidget);
  });

  testWidgets('settings choice leads to the form, Back returns to it', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libraries'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add a library'));
    await tester.tap(find.text('Add a library'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryForm), findsNothing);
    final continueButton = find.widgetWithText(FilledButton, 'Continue');
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);

    await choose(tester, 'Create a new library');
    expect(find.byType(LibraryForm), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(LibraryForm), findsNothing);
    expect(tester.widget<FilledButton>(continueButton).onPressed, isNotNull);
  });

  testWidgets('first run wizard goes on to REAPER, then opens To sort', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Organize a collaboration folder');
    await tester.enterText(find.byType(TextField), 'Band');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose…').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose…').last);
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Organize'));
    await tester.pumpAndSettle();
    expect(catalog.organized, ['Band']);

    // The REAPER step follows, "To sort" opens at the end.
    expect(find.text('STEP 3 OF 3'), findsOneWidget);
    await tester.tap(find.text('Finish'));
    await tester.pumpAndSettle();
    expect(find.byType(FirstRunWizard), findsNothing);
    expect(find.byType(ToSortPage), findsOneWidget);
  });

  testWidgets('settings offer to organize a collaboration folder', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libraries'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add a library'));
    await tester.tap(find.text('Add a library'));
    await tester.pumpAndSettle();
    await choose(tester, 'Organize a collaboration folder');
    // The dialogs are closed: the wizard is a page over the library.
    expect(find.text('Name of the library'), findsOneWidget);
    expect(find.text('Add a library'), findsNothing);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Name of the library'), findsNothing);
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  testWidgets('first run wizard can be postponed', (tester) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.byType(FirstRunWizard), findsNothing);
    expect(settings.saved, isEmpty);
  });

  testWidgets('settings remove a library after confirmation', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libraries'));
    await tester.pumpAndSettle();
    expect(find.text('/music/Old'), findsOneWidget);
    expect(find.textContaining('alternate path'), findsNothing);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove “Band”?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(catalog.removed, isEmpty);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove').last);
    await tester.pumpAndSettle();
    expect(catalog.removed, [band.id]);
    expect(find.text('No library yet.'), findsOneWidget);
  });

  testWidgets('settings add a library', (tester) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libraries'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add a library'));
    await tester.tap(find.text('Add a library'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');

    await tester.tap(find.text('Choose…').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free tree'));
    await tester.tap(find.widgetWithText(FilledButton, 'Add a library'));
    await tester.pumpAndSettle();
    expect(catalog.added.single.$3, isNull);
    expect(find.text('/music/Band'), findsOneWidget);
  });

  testWidgets('Enter in the name of a library adds it when it can', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libraries'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add a library'));
    await tester.tap(find.text('Add a library'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    final name = find.descendant(
      of: find.byType(LibraryForm),
      matching: find.byType(TextField),
    );

    // No folder yet: nothing happens.
    await tester.enterText(name.first, 'Band');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(LibraryForm), findsOneWidget);
    expect(find.text('Choose…'), findsWidgets);

    await tester.tap(find.text('Choose…').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free tree'));
    await tester.enterText(name.first, 'Band');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(catalog.added, hasLength(1));
    expect(find.byType(LibraryForm), findsNothing);
  });

  testWidgets('an existing library keeps or changes its layout', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    final custom = Layout(const [LayoutLevel('client'), LayoutLevel('spot')]);
    existingLibrary = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: custom,
    );
    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already holds a library'), findsOneWidget);
    expect(find.text('client / spot'), findsOneWidget);

    await tester.ensureVisible(find.text('Create library'));
    await tester.tap(find.text('Create library'));
    await tester.pumpAndSettle();
    expect(catalog.added.single.$3, same(custom));
  });

  testWidgets('an existing template library is preselected', (tester) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    existingLibrary = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: Layout.film(),
    );
    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();
    expect(find.text('Current organization'), findsNothing);
    await tester.ensureVisible(find.text('Create library'));
    await tester.tap(find.text('Create library'));
    await tester.pumpAndSettle();
    expect(catalog.added.single.$3!.leaf.key, 'scene');
  });

  testWidgets('a library holding titles shows its layout only', (tester) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    existingLibrary = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: Layout.projectOriented(),
    ).withKnownValues([KnownValue('Band')]);
    existingProjects = true;
    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('organization is fixed'), findsOneWidget);
    expect(find.text('Project-oriented'), findsOneWidget);
    expect(find.text('Classic'), findsNothing);
    expect(find.text('Free tree'), findsNothing);

    await tester.ensureVisible(find.text('Create library'));
    await tester.tap(find.text('Create library'));
    await tester.pumpAndSettle();
    expect(catalog.added.single.$3!.levels, hasLength(2));
  });

  testWidgets('a folder holding projects asks its known values', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    existingProjects = true;
    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();
    expect(find.text('Known values'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(KnownValuesEditor),
        matching: find.text('Band'),
      ),
      findsOneWidget,
    );
    expect(find.text('First album'), findsOneWidget);

    // No known values for the free tree.
    await tester.ensureVisible(find.text('Free tree'));
    await tester.tap(find.text('Free tree'));
    await tester.pumpAndSettle();
    expect(find.text('Known values'), findsNothing);
    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();
    expect(find.text('First album'), findsOneWidget);

    FilledButton submit() =>
        tester.widget(find.widgetWithText(FilledButton, 'Create library'));
    await tester.ensureVisible(find.byTooltip('Remove “First album”'));
    await tester.tap(find.byTooltip('Remove “First album”'));
    await tester.pumpAndSettle();
    expect(find.textContaining('at least one value below it'), findsOneWidget);
    expect(submit().onPressed, isNull);
    await tester.tap(find.widgetWithText(TextButton, 'Unassigned'));
    await tester.pumpAndSettle();
    expect(find.textContaining('at least one value below it'), findsNothing);

    // Add an artist, then its album.
    await tester.enterText(
      find.widgetWithText(TextField, 'Add Artist'),
      'Solo',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Add Artist'));
    await tester.pumpAndSettle();
    expect(submit().onPressed, isNull);
    await tester.enterText(
      find.widgetWithText(TextField, 'Add Album').last,
      'Live',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Create library'));
    await tester.tap(find.text('Create library'));
    await tester.pumpAndSettle();
    expect(catalog.knownValues, const [
      KnownValue('Band', [KnownValue(Layout.unassigned)]),
      KnownValue('Solo', [KnownValue('Live')]),
    ]);
  });

  testWidgets('the library form orders its fields and drops the badge', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    existingProjects = true;
    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();

    final tops = [
      for (final label in [
        'Name',
        'Folder',
        'Mode',
        'Organization',
        'Known values',
      ])
        tester.getTopLeft(find.text(label)).dy,
    ];
    expect(tops, orderedEquals([...tops]..sort()));
    expect(find.text('Recommended'), findsNothing);

    // Only the levels below an artist offer an unassigned album.
    expect(find.widgetWithText(TextButton, 'Unassigned'), findsOneWidget);
    await tester.ensureVisible(find.text('Project-oriented'));
    await tester.tap(find.text('Project-oriented'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'Unassigned'), findsNothing);
  });

  testWidgets('the library form fills the folder while discovering', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    existingProjects = true;
    discovery = Completer<void>();
    await tester.tap(find.text('Choose…'));
    await tester.pump();

    FilledButton submit() =>
        tester.widget(find.widgetWithText(FilledButton, 'Create library'));
    expect(find.text('/music/Band'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(submit().onPressed, isNull);

    discovery!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('First album'), findsOneWidget);
    expect(submit().onPressed, isNotNull);
  });

  testWidgets('a layout choice keeps the folder discovery running', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    existingProjects = true;
    discovery = Completer<void>();
    await tester.tap(find.text('Choose…'));
    await tester.pump();

    await tester.ensureVisible(find.text('Free tree'));
    await tester.tap(find.text('Free tree'));
    await tester.pump();
    FilledButton submit() =>
        tester.widget(find.widgetWithText(FilledButton, 'Create library'));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(submit().onPressed, isNull);

    discovery!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(submit().onPressed, isNotNull);
  });

  testWidgets('a new folder forgets the layout lock of the previous one', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    existingLibrary = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: Layout.projectOriented(),
    );
    existingProjects = true;
    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();
    expect(find.text('Classic'), findsNothing);

    // A second folder, whose discovery is still running.
    existingLibrary = null;
    existingProjects = false;
    discovery = Completer<void>();
    await tester.tap(find.text('Choose…'));
    await tester.pump();
    expect(find.text('Classic'), findsOneWidget);

    discovery!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('the latest known values request ends the discovery', (
    tester,
  ) async {
    await pumpApp(tester, configured: const []);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await choose(tester, 'Create a new library');
    existingProjects = true;
    await tester.tap(find.text('Choose…'));
    await tester.pumpAndSettle();

    final first = Completer<void>();
    final second = Completer<void>();
    prefillGates.addAll([first, second]);
    await tester.tap(find.text('Classic'));
    await tester.pump();
    await tester.tap(find.text('Classic'));
    await tester.pump();

    FilledButton submit() =>
        tester.widget(find.widgetWithText(FilledButton, 'Create library'));
    // The first request ends while the second one still runs.
    first.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(submit().onPressed, isNull);

    second.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('First album'), findsOneWidget);
    expect(submit().onPressed, isNotNull);
  });

  testWidgets('settings remove all the unused children of a value', (
    tester,
  ) async {
    await pumpApp(
      tester,
      indexed: {
        band.id: Library(
          id: band.id,
          mode: LibraryMode.local,
          layout: Layout.classic(),
        ),
      },
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libraries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Known values'));
    await tester.pumpAndSettle();

    IconButton removeAll() => tester.widget(
      find.ancestor(
        of: find.byTooltip('Remove all children'),
        matching: find.byType(IconButton),
      ),
    );
    expect(removeAll().onPressed, isNotNull);
    await tester.tap(find.byTooltip('Remove all children'));
    await tester.pumpAndSettle();
    expect(find.text('Live'), findsNothing);
    expect(find.text('First album'), findsOneWidget);
    expect(removeAll().onPressed, isNull);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(catalog.knownValues, const [
      KnownValue('Band', [KnownValue('First album')]),
    ]);
  });

  testWidgets('level chips hide a single value and offer unassigned', (
    tester,
  ) async {
    Title title(String album, String name) => Title(
      id: NodeId.generate(),
      libraryId: demoLibrary.id,
      path: 'Band/$album/$name',
      levels: {'artist': 'Band', 'album': album, 'title': name},
      // Two versions to adopt: the counter still counts one title.
      versions: [
        for (final file in ['$name.rpp', '$name 2.rpp'])
          Version(fileName: file, modified: DateTime(2026), size: 1),
      ],
    );
    await pumpApp(
      tester,
      titles: [
        title(Layout.unassigned, 'First song'),
        title('Live', 'Other song'),
      ],
    );
    expect(find.text('ARTIST'), findsNothing);
    expect(find.text('TO ADOPT // 2'), findsOneWidget);
    // The card counts the versions to adopt of its title.
    expect(
      find.descendant(
        of: find.widgetWithText(TitleCard, 'First song'),
        matching: find.textContaining('2 TO ADOPT'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('ALBUM'));
    await tester.pumpAndSettle();
    expect(find.text('Unassigned'), findsOneWidget);
  });

  testWidgets('a library without titles still leads to its items to sort', (
    tester,
  ) async {
    await pumpApp(
      tester,
      issues: [
        (
          library: band.id,
          source: RootKind.workspace,
          kind: ReportKind.orphanNode,
          item: const ReportItem('Band/Old/.node.json'),
        ),
      ],
    );
    expect(find.text('TO SORT // 1'), findsOneWidget);
  });

  testWidgets('settings edit the known values of a library', (tester) async {
    await pumpApp(
      tester,
      indexed: {
        band.id: Library(
          id: band.id,
          mode: LibraryMode.local,
          layout: Layout.classic(),
        ),
      },
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libraries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Known values'));
    await tester.pumpAndSettle();
    expect(find.text('Known values · Band'), findsOneWidget);
    expect(find.textContaining('still used by a folder'), findsOneWidget);

    IconButton remove(String value) => tester.widget(
      find.ancestor(
        of: find.byTooltip('Remove “$value”'),
        matching: find.byType(IconButton),
      ),
    );
    expect(remove('First album').onPressed, isNull);
    expect(remove('Band').onPressed, isNull);
    await tester.tap(find.byTooltip('Remove “Live”'));
    await tester.pumpAndSettle();
    expect(find.text('Live'), findsNothing);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(catalog.knownValues, const [
      KnownValue('Band', [KnownValue('First album')]),
    ]);
  });

  testWidgets('settings declare the members of a library', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Libraries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Members'));
    await tester.pumpAndSettle();
    expect(find.text('Members · Band'), findsOneWidget);
    Finder field([String? text]) => find.descendant(
      of: find.byType(AlertDialog),
      matching: text == null
          ? find.byType(TextField)
          : find.widgetWithText(TextField, text),
    );
    // Without declared members, the local member is proposed.
    expect(field('Alice'), findsOneWidget);

    FilledButton save() =>
        tester.widget(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.text('Add a member'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a name'), findsOneWidget);
    expect(save().onPressed, isNull);
    await tester.enterText(field().last, 'alice ');
    await tester.pumpAndSettle();
    expect(find.text('Name already used'), findsOneWidget);
    // Enter saves nothing while a name is wrong.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Members · Band'), findsOneWidget);
    expect(catalog.members, isEmpty);
    await tester.enterText(field().last, 'Bob');
    await tester.tap(find.text('Add a member'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove this member').last);
    await tester.pumpAndSettle();
    expect(field(), findsNWidgets(2));

    // Enter in a name field saves, as the button does.
    await tester.enterText(field().first, 'Alice');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Members · Band'), findsNothing);
    await tester.pumpAndSettle();
    expect(catalog.members, [
      const Member(MemberId('M'), 'Alice'),
      isA<Member>().having((m) => m.name, 'name', 'Bob'),
    ]);

    // Declared members are loaded as they are.
    await tester.tap(find.text('Members'));
    await tester.pumpAndSettle();
    expect(field('Bob'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Members · Band'), findsNothing);
  });

  testWidgets('filters by tag and saves the filter', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    expect(find.byType(TitleCard), findsNWidgets(12));

    await tester.tap(find.text('ARTIST'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Other Artist'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(1200, 790));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(MenuItemButton, 'Other Artist'), findsNothing);
    expect(find.byType(TitleCard), findsNWidgets(6));
    expect(find.text('ARTIST // OTHER ARTIST'), findsOneWidget);
    expect(settings.saved.last.navigation.filter.levels, {
      'artist': {'Other Artist'},
    });

    await tester.tap(find.text('CLEAR FILTERS'));
    await tester.pumpAndSettle();
    expect(find.byType(TitleCard), findsNWidgets(12));
  });

  testWidgets('filters by library, mode, status, owner and plugins', (
    tester,
  ) async {
    const demo = LibraryEntry(
      id: LibraryId('demo'),
      displayName: 'Demo',
      workspaceRoot: '/music/Demo',
    );
    await pumpApp(
      tester,
      titles: demoTitles(),
      configured: const [
        demo,
        LibraryEntry(
          id: LibraryId('empty'),
          displayName: 'Empty',
          workspaceRoot: '/music/Empty',
        ),
      ],
      navigation: const NavigationSettings(
        filter: TitleFilter(
          // A saved filter may name a library without titles, or a removed
          // one.
          libraries: {LibraryId('demo'), LibraryId('empty'), LibraryId('gone')},
          modes: {LibraryMode.local},
          owners: {MemberId('demo-member')},
          missingPlugins: true,
        ),
      ),
    );
    TitleFilter filter() => settings.saved.last.navigation.filter;

    Future<void> toggle(String chip, String value) async {
      await tester.tap(find.text(chip));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, value));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(1200, 790));
      await tester.pumpAndSettle();
    }

    await toggle('LIBRARY // 3', 'gone');
    await toggle('LIBRARY // 2', 'Empty');
    expect(filter().libraries, {const LibraryId('demo')});
    await toggle('LIBRARY // DEMO', 'Demo');
    expect(filter().libraries, isEmpty);
    await toggle('MODE // LOCAL', 'Local');
    expect(filter().modes, isEmpty);
    // An owner without a known name is shown as unknown, never as an id.
    await toggle('OWNER // UNKNOWN', 'Unknown');
    expect(filter().owners, isEmpty);
    await toggle('STATUS', 'Mixing');
    expect(filter().statuses, {'mixing'});

    await tester.tap(find.text('MISSING PLUGINS'));
    await tester.pumpAndSettle();
    expect(filter().missingPlugins, isFalse);
    expect(find.text('MISSING PLUGINS'), findsNothing);
  });

  testWidgets('offers only the filters with two values or more', (
    tester,
  ) async {
    final one = demoTitles().first;
    await pumpApp(tester, titles: [one]);
    // Nothing to filter on, nothing to save a view of.
    expect(find.text('VIEWS'), findsNothing);
    expect(find.textContaining('STATUS'), findsNothing);
    expect(find.text('MISSING MEDIA'), findsNothing);
    expect(find.text('NO VERSION'), findsNothing);
  });

  testWidgets('a saved view keeps the views chip without filters', (
    tester,
  ) async {
    final one = demoTitles().first;
    await pumpApp(
      tester,
      titles: [one],
      navigation: const NavigationSettings(
        savedViews: [SavedView(name: 'Mine')],
      ),
    );
    expect(find.text('VIEWS'), findsOneWidget);
  });

  testWidgets('filters by tags, missing media and no version', (tester) async {
    final titles = demoTitles();
    Title tagged(Title t, List<String> tags, {int trashed = 0}) => Title(
      id: t.id,
      libraryId: t.libraryId,
      path: t.path,
      levels: t.levels,
      tags: tags,
      versions: trashed > 0 ? const [] : t.versions,
      versionStatuses: t.versionStatuses,
      trashedVersions: trashed,
    );
    final shown = [
      tagged(titles[0], ['Rock']),
      tagged(titles[1], ['rock', 'Live']),
      tagged(titles[2], const [], trashed: 2),
    ];
    await pumpApp(
      tester,
      titles: shown,
      issues: [
        (
          library: shown[0].libraryId,
          source: RootKind.workspace,
          kind: ReportKind.missingMedia,
          item: ReportItem(
            '${shown[0].path}/${shown[0].versions.first.fileName}',
          ),
        ),
      ],
    );
    TitleFilter filter() => settings.saved.last.navigation.filter;

    await tester.tap(find.text('TAGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Live'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(1200, 790));
    await tester.pumpAndSettle();
    expect(filter().tags, {'Live'});
    expect(find.byType(TitleCard), findsOneWidget);
    await tester.tap(find.text('CLEAR FILTERS'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('MISSING MEDIA'));
    await tester.pumpAndSettle();
    expect(filter().missingMedia, isTrue);
    expect(find.byType(TitleCard), findsOneWidget);
    await tester.tap(find.text('MISSING MEDIA'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('NO VERSION'));
    await tester.pumpAndSettle();
    expect(filter().noVersion, isTrue);
    expect(find.byType(TitleCard), findsOneWidget);
  });

  testWidgets('a saved tag is checked whatever its case', (tester) async {
    final t = demoTitles().first;
    await pumpApp(
      tester,
      titles: [
        Title(
          id: t.id,
          libraryId: t.libraryId,
          path: t.path,
          levels: t.levels,
          tags: const ['rock'],
          versions: t.versions,
        ),
      ],
      navigation: const NavigationSettings(filter: TitleFilter(tags: {'Rock'})),
    );
    await tester.tap(find.text('TAGS // ROCK'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'rock'));
    await tester.pumpAndSettle();
    expect(settings.saved.last.navigation.filter.tags, isEmpty);
  });

  testWidgets('list view sorts by every column and opens the overview', (
    tester,
  ) async {
    final titles = demoTitles();
    await pumpApp(tester, titles: titles);
    await tester.tap(find.byTooltip('List'));
    await tester.pumpAndSettle();
    final headers = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_HeaderCell',
    );
    expect(headers, findsNWidgets(8));

    // Name: ascending, then descending, then unsorted.
    final names = [for (final t in titles) titleName(t)]..sort();
    double top(String name) => tester.getTopLeft(find.text(name).first).dy;
    await tester.tap(headers.first);
    await tester.pumpAndSettle();
    expect(top(names.first), lessThan(top(names[1])));
    expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
    await tester.tap(headers.first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_downward_rounded), findsOneWidget);
    await tester.tap(headers.first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);

    for (var i = 1; i < 8; i++) {
      for (var tap = 0; tap < 2; tap++) {
        await tester.tap(headers.at(i));
        await tester.pumpAndSettle();
      }
    }

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text(names.first).first));
    await tester.pumpAndSettle();
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();

    await tester.tap(find.text(names.first).first);
    await tester.pumpAndSettle();
    expect(find.byType(Overview), findsOneWidget);
  });

  testWidgets('tree view groups several libraries', (tester) async {
    const other = LibraryEntry(
      id: LibraryId('L2'),
      displayName: 'Side project',
      workspaceRoot: '/music/Side',
    );
    const demo = LibraryEntry(
      id: LibraryId('demo'),
      displayName: 'Demo',
      workspaceRoot: '/music/Demo',
    );
    final titles = [
      for (final (i, t) in demoTitles().indexed)
        i.isEven
            ? t
            : Title(
                id: t.id,
                libraryId: other.id,
                path: t.path,
                levels: t.levels,
                versions: t.versions,
                versionStatuses: t.versionStatuses,
              ),
    ];
    await pumpApp(
      tester,
      titles: titles,
      configured: const [demo, other],
      navigation: const NavigationSettings(displayMode: DisplayMode.tree),
    );
    expect(find.text('Demo'), findsWidgets);
    expect(find.text('Side project'), findsOneWidget);
    final hidden = titleName(titles[1]);
    expect(find.text(hidden), findsOneWidget);

    await tester.tap(find.text('Side project'));
    await tester.pumpAndSettle();
    expect(find.text(hidden), findsNothing);
    await tester.tap(find.text('Side project'));
    await tester.pumpAndSettle();
    expect(find.text(hidden), findsOneWidget);
  });

  testWidgets('another member\'s version opens after confirmation', (
    tester,
  ) async {
    await pumpApp(
      tester,
      titles: demoTitles(),
      indexed: {
        demoLibrary.id: Library(
          id: demoLibrary.id,
          mode: LibraryMode.collab,
          layout: demoLibrary.layout,
          collab: const CollabSettings(groupId: GroupId('G')),
        ),
      },
    );
    Future<void> open() async {
      await tester.tap(find.text('Midnight Ferry'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.widgetWithText(TitleCard, 'Midnight Ferry'),
          matching: find.byTooltip('Open in REAPER'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Not your version'), findsOneWidget);
    }

    await open();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Not your version'), findsNothing);

    await tester.tapAt(const Offset(1200, 790));
    await tester.pumpAndSettle();
    await open();
    await tester.tap(find.text('Open anyway'));
    await tester.pumpAndSettle();
    expect(reaper.opened, ['Versions/Midnight Ferry v1/Midnight Ferry v1.rpp']);
  });

  testWidgets('opens and restores the backup points of a version', (
    tester,
  ) async {
    final titles = demoTitles();
    final ferry = titles.firstWhere((t) => titleName(t) == 'Midnight Ferry');
    await pumpApp(
      tester,
      titles: titles,
      history: {
        for (final v in ferry.versions)
          if (v.metadata case final m?)
            v.fileName: [
              Backup(
                path: 'x/.history/b.rpp',
                versionId: m.id,
                created: DateTime(2026, 11, 2, 10, 30),
              ),
            ],
      },
    );
    await tester.tap(find.text('Midnight Ferry'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    final backupRow = find.ancestor(
      of: find.byIcon(Icons.history_rounded),
      matching: find.byType(Row),
    );
    final open = find.descendant(
      of: backupRow.first,
      matching: find.byTooltip('Open in REAPER'),
    );

    Future<void> expectNotice(String text) async {
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
    }

    await tester.tap(open);
    await tester.pumpAndSettle();
    backupOpening = false;
    await tester.tap(open);
    await expectNotice(
      'REAPER was not found. Set its location in the settings.',
    );
    backupOpening = StateError('boom');
    await tester.tap(open);
    await expectNotice('The operation failed: Bad state: boom');

    final restore = find.descendant(
      of: backupRow.first,
      matching: find.text('Restore'),
    );
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(find.text('Restore this backup point?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await expectNotice('Backup point restored');
    expect(versions.restored, hasLength(1));
  });

  testWidgets('restores the search query', (tester) async {
    await pumpApp(
      tester,
      titles: demoTitles(),
      navigation: const NavigationSettings(query: 'tide'),
    );
    expect(find.byType(TitleCard), findsOneWidget);
    expect(find.widgetWithText(TextField, 'tide'), findsOneWidget);
  });

  testWidgets('switches to list and tree views', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await tester.tap(find.byTooltip('List'));
    await tester.pumpAndSettle();
    expect(find.byType(TitleCard), findsNothing);
    expect(find.text('Northern Lights'), findsOneWidget);
    expect(settings.saved.last.navigation.displayMode, DisplayMode.list);

    await tester.tap(find.byTooltip('Tree'));
    await tester.pumpAndSettle();
    expect(find.text('Other Artist'), findsOneWidget);
    expect(find.text('Paper Boats'), findsOneWidget);
    await tester.tap(find.text('Other Artist'));
    await tester.pumpAndSettle();
    expect(find.text('Paper Boats'), findsNothing);
    expect(find.text('Northern Lights'), findsOneWidget);
  });

  testWidgets('shows a title overview with its recent versions', (
    tester,
  ) async {
    await pumpApp(tester, titles: demoTitles());
    await tester.tap(find.text('Midnight Ferry'));
    await tester.pumpAndSettle();
    expect(find.byType(Overview), findsOneWidget);
    // One line per version, named by its label.
    expect(find.textContaining('take 1'), findsOneWidget);
    expect(find.textContaining('take 4'), findsOneWidget);
    expect(find.textContaining('take 5'), findsNothing);
    expect(find.text('All 5 versions'), findsOneWidget);
    expect(find.text('Create a backup point'), findsNothing);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('take 1'), findsNothing);
  });

  testWidgets('overview closes on a click outside', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await tester.tap(find.text('Midnight Ferry'));
    await tester.pumpAndSettle();
    expect(find.byType(Overview), findsOneWidget);
    await tester.tapAt(const Offset(20, 300));
    await tester.pumpAndSettle();
    expect(find.byType(Overview), findsNothing);
  });

  testWidgets('Escape clears the search first, then closes the overview', (
    tester,
  ) async {
    await pumpApp(tester, titles: demoTitles());
    // A click on a card takes the focus from the search (desktop, mouse).
    await tester.tap(
      find.text('Midnight Ferry'),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.byType(Overview), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Overview), findsNothing);

    // Beside the actions the hovered card shows over its title.
    await tester.tapAt(
      tester.getCenter(find.widgetWithText(TitleCard, 'Midnight Ferry')) +
          const Offset(-60, 40),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Midnight');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Northern Lights'), findsOneWidget);
    expect(find.byType(Overview), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(Overview), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('opens the title detail over the library and goes back', (
    tester,
  ) async {
    await pumpApp(tester, titles: demoTitles());
    await tester.tap(find.text('Midnight Ferry'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TitleDetailPage), findsOneWidget);
    // The versions list shows the labels, not the file names.
    expect(find.text('take 5'), findsOneWidget);
    expect(find.text('Create a backup point'), findsOneWidget);
    expect(find.text('No backup point yet.'), findsOneWidget);
    expect(find.text('BPM'), findsOneWidget);
    expect(find.text('TRACKS'), findsOneWidget);

    // The pane shows the label as heading, not the file name.
    await tester.tap(find.text('take 5'));
    await tester.pumpAndSettle();
    expect(find.text('take 5'), findsNWidgets(2));
    expect(find.text('Midnight Ferry v5'), findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(TitleDetailPage), findsNothing);
    expect(find.byType(Overview), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(TitleDetailPage), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TitleDetailPage), findsNothing);
  });

  testWidgets('the overview shows the tags of a title once, read only', (
    tester,
  ) async {
    Title withTags(Title t, List<String> tags) => Title(
      id: t.id,
      libraryId: t.libraryId,
      path: t.path,
      levels: t.levels,
      tags: tags,
      versions: t.versions,
      versionStatuses: t.versionStatuses,
    );
    final all = demoTitles();
    await pumpApp(
      tester,
      titles: [
        withTags(all.first, const ['live', 'demo']),
        ...all.skip(1).map((t) => withTags(t, const [])),
      ],
    );
    await tester.tap(find.text(titleName(all.first)).first);
    await tester.pumpAndSettle();
    final overview = find.byType(Overview);
    for (final tag in ['live', 'demo']) {
      expect(
        find.descendant(of: overview, matching: find.text(tag)),
        findsOneWidget,
      );
    }
    final pills = find.descendant(of: overview, matching: find.byType(Pill));
    expect(
      tester.widgetList<Pill>(pills).where((p) => p.onDeleted != null),
      isEmpty,
    );

    await tester.tap(find.text(titleName(all[1])).first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: overview, matching: find.text('live')),
      findsNothing,
    );
  });

  testWidgets('a title of the repository is read only (#181)', (tester) async {
    await pumpApp(
      tester,
      titles: [
        for (final t in demoTitles())
          t.levels['title'] == 'Glass Garden'
              ? Title(
                  id: t.id,
                  libraryId: t.libraryId,
                  path: t.path,
                  levels: t.levels,
                  tags: const ['live'],
                  versions: t.versions,
                  versionStatuses: t.versionStatuses,
                  source: RootKind.repository,
                )
              : t,
      ],
    );
    // Its version not adopted is not to adopt: no chip, no badge.
    expect(find.textContaining('TO ADOPT'), findsNothing);
    final card = find.widgetWithText(TitleCard, 'Glass Garden');
    await tester.tap(find.text('Glass Garden'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: card, matching: find.byTooltip('Open in REAPER')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open in REAPER'),
      ),
      findsNothing,
    );
    await tester.tap(
      find.descendant(of: card, matching: find.byTooltip('More actions')),
    );
    await tester.pumpAndSettle();
    expect(find.text('New version'), findsNothing);
    expect(find.text('Create a backup point'), findsNothing);
    expect(find.text('Show in file explorer'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    final detail = find.byType(TitleDetailPage);
    expect(detail, findsOneWidget);
    // Readable: the facts of the version, its tags; no version to adopt.
    expect(find.text('BPM'), findsOneWidget);
    expect(
      find.descendant(of: detail, matching: find.text('1 version not adopted')),
      findsNothing,
    );
    expect(find.text('live'), findsOneWidget);
    for (final label in [
      'New version',
      'Adopt',
      'Open in REAPER',
      'Create a backup point',
    ]) {
      expect(find.text(label), findsNothing, reason: label);
    }
    for (final tooltip in [
      'More actions',
      'Add a tag',
      'Remove the tag live',
    ]) {
      expect(
        find.descendant(of: detail, matching: find.byTooltip(tooltip)),
        findsNothing,
        reason: tooltip,
      );
    }
    await tester.tap(find.text('TRASH'));
    await tester.pumpAndSettle();
    expect(find.textContaining('score.pdf'), findsOneWidget);
    expect(find.text('Empty the trash'), findsNothing);
    expect(find.byTooltip('Delete permanently'), findsNothing);
  });

  testWidgets('a card opens its latest version in REAPER', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await tester.tap(find.text('Midnight Ferry'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(TitleCard, 'Midnight Ferry'),
        matching: find.byTooltip('Open in REAPER'),
      ),
    );
    await tester.pumpAndSettle();
    expect(reaper.opened, ['Versions/Midnight Ferry v1/Midnight Ferry v1.rpp']);

    await tester.tap(
      find.descendant(
        of: find.widgetWithText(TitleCard, 'Midnight Ferry'),
        matching: find.byTooltip('More actions'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show in file explorer'), findsOneWidget);
  });

  testWidgets('saves and applies a view', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await tester.enterText(find.byType(TextField), 'tide');
    await tester.tap(find.text('VIEWS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save current view…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Tide');
    await tester.tap(find.text('Save current view'));
    await tester.pumpAndSettle();
    expect(settings.saved.last.navigation.savedViews.single.query, 'tide');

    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.byType(TitleCard), findsNWidgets(12));
    await tester.tap(find.text('VIEWS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tide'));
    await tester.pumpAndSettle();
    expect(find.byType(TitleCard), findsOneWidget);
    expect(find.widgetWithText(TextField, 'tide'), findsOneWidget);
  });

  testWidgets('adopts a version after the REAPER warning', (tester) async {
    final reaperOpen = ValueNotifier(true);
    await pumpApp(tester, titles: demoTitles(), reaperOpen: reaperOpen);
    // Hidden on the cards of titles without versions to adopt.
    expect(find.textContaining(' TO ADOPT'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(TitleCard, 'Glass Garden'),
        matching: find.textContaining('1 TO ADOPT'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('TO ADOPT // 1'));
    await tester.pumpAndSettle();
    expect(find.byType(TitleCard), findsOneWidget);
    await tester.tap(find.text('Glass Garden'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(Overview),
        matching: find.text('1 version not adopted'),
      ),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    // Left to the To sort page: the detail does not count them.
    expect(
      find.descendant(
        of: find.byType(TitleDetailPage),
        matching: find.text('1 version not adopted'),
      ),
      findsNothing,
    );

    // The label is required.
    Finder adoptButton() => find.widgetWithText(FilledButton, 'Adopt');
    expect(tester.widget<FilledButton>(adoptButton()).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Label'), 'intro');
    await tester.pump();
    final slow = pending = Completer<void>();
    await tester.tap(find.text('Adopt'));
    await tester.pumpAndSettle();
    expect(find.text('REAPER is open'), findsOneWidget);
    expect(busyLabel, findsNothing);
    reaperOpen.value = false;
    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(busyLabel, findsOneWidget);
    slow.complete();
    await tester.pumpAndSettle();
    expect(busyLabel, findsNothing);
    expect(versions.adopted, [
      ('Versions/Glass Garden v1/Glass Garden v1.rpp', 'intro'),
    ]);
  });

  testWidgets('shows the absolute path of the selected version', (
    tester,
  ) async {
    await pumpApp(
      tester,
      titles: demoTitles(),
      configured: const [
        LibraryEntry(
          id: LibraryId('demo'),
          displayName: 'Demo',
          workspaceRoot: '/music/Demo',
        ),
      ],
    );
    await tester.tap(find.text('Glass Garden'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        p.joinAll([
          '/music/Demo',
          'Sample Artist',
          'Album 1',
          'Glass Garden',
          'Versions',
          'Glass Garden v1',
          'Glass Garden v1.rpp',
        ]),
      ),
      findsOneWidget,
    );
    // The size of the version folder, by kind of file.
    expect(find.textContaining('3.5 MB'), findsWidgets);
    expect(
      find.text('Media 3.0 MB · Backup points 512 KB · Project 2.0 KB'),
      findsOne,
    );
    await tester.tap(find.byTooltip('Show in file explorer'));
    expect(revealed, [
      p.joinAll([
        '/music/Demo',
        'Sample Artist',
        'Album 1',
        'Glass Garden',
        'Versions',
        'Glass Garden v1',
        'Glass Garden v1.rpp',
      ]),
    ]);
  });

  testWidgets('lists the versions by label, adoption and status', (
    tester,
  ) async {
    Version version(String file, {String? label}) => Version(
      fileName: file,
      modified: DateTime(2026, 11, 2),
      size: 1,
      metadata: label == null
          ? null
          : VersionMetadata(
              id: VersionId('id-$file'),
              owner: const MemberId('M'),
              label: label,
            ),
    );
    final title = Title(
      id: const NodeId('t'),
      libraryId: demoLibrary.id,
      path: 'Band/First album/Opening',
      levels: const {
        'artist': 'Band',
        'album': 'First album',
        'title': 'Opening',
      },
      versions: [
        version('Opening mix.rpp', label: 'mix'),
        // Label from the file name fallback of the scan (SPEC §4.2).
        version('Opening raw.rpp', label: 'Opening raw'),
        version('Opening old.rpp'),
      ],
      versionStatuses: const {'id-Opening mix.rpp': 'mixing'},
    );
    await pumpApp(tester, titles: [title]);
    await tester.tap(find.text('Opening'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();

    // Labels only; generic labels followed by the file name, in italic.
    expect(find.text('mix'), findsNWidgets(2)); // list and pane heading
    expect(find.textContaining('Opening mix'), findsNothing);
    expect(find.text('Opening raw'), findsOneWidget);
    expect(find.textContaining('· Opening raw.rpp'), findsNothing);
    expect(find.textContaining('· Opening old.rpp'), findsOneWidget);
    // Adopted versions: their light is lit.
    final lights = tester.widgetList<Led>(
      find.descendant(of: find.byType(VersionItem), matching: find.byType(Led)),
    );
    expect(lights.where((l) => l.lit), hasLength(2));
    expect(find.text('MIXING'), findsWidgets);

    // Not adopted: list label and badge next to the version name.
    await tester.tap(find.textContaining('· Opening old.rpp'));
    await tester.pumpAndSettle();
    expect(find.text('Not adopted'), findsOneWidget);
    expect(find.text('NOT ADOPTED'), findsOneWidget);
    // Pane heading: the file name with its extension, in italic.
    expect(
      tester.widget<Text>(find.text('Opening old.rpp')).style?.fontStyle,
      FontStyle.italic,
    );
  });

  testWidgets('adopts a version for a declared member', (tester) async {
    await pumpApp(
      tester,
      titles: demoTitles(),
      indexed: {
        demoLibrary.id: demoLibrary.withMembers(const [
          Member(MemberId('B'), 'Bob'),
          Member(MemberId('demo-member'), 'Carol'),
        ]),
      },
    );
    await tester.tap(find.text('TO ADOPT // 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Glass Garden'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();

    // The local member is not declared: the first member is proposed.
    expect(find.text('Bob'), findsOneWidget);
    await tester.tap(find.text('Bob'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Carol').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Label'), 'intro');
    await tester.pump();
    await tester.tap(find.text('Adopt'));
    await tester.pumpAndSettle();
    expect(versions.adoptedOwners, [const MemberId('demo-member')]);
  });

  testWidgets('offers to make a duplicate a new version', (tester) async {
    final metadata = VersionMetadata(
      id: VersionId.generate(),
      owner: const MemberId('M'),
      label: 'take',
    );
    Version version(String name) => Version(
      fileName: name,
      modified: DateTime(2026, 11, 1),
      size: 1,
      metadata: metadata,
    );
    await pumpApp(
      tester,
      titles: [
        Title(
          id: NodeId.generate(),
          libraryId: demoLibrary.id,
          path: 'Band/Album/Song',
          levels: const {'artist': 'Band', 'album': 'Album', 'title': 'Song'},
          versions: [version('Song.rpp'), version('Song copy.rpp')],
        ),
      ],
    );
    await tester.tap(find.text('Song'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 duplicated versions'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Same identity as'), findsOneWidget);

    await tester.tap(find.text('Make it a new version'));
    await tester.pumpAndSettle();
    expect(versions.separated, hasLength(1));
  });

  Future<void> openMidnightFerry(WidgetTester tester) async {
    await tester.tap(find.text('Midnight Ferry'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('creates a version with a suggested file name', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    await tester.tap(find.text('New version'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Midnight Ferry'), findsOne);
    // The label is required.
    Finder createButton() => find.widgetWithText(FilledButton, 'New version');
    expect(tester.widget<FilledButton>(createButton()).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Label'), ' ');
    await tester.pump();
    expect(find.text('A label is required'), findsOne);
    expect(tester.widget<FilledButton>(createButton()).onPressed, isNull);

    await tester.enterText(find.widgetWithText(TextField, 'Label'), 'bridge');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Midnight Ferry - bridge'), findsOne);
    await tester.tap(find.text('Copy of “Midnight Ferry v1”'));
    await tester.pump();
    final slow = pending = Completer<void>();
    // The button follows the chosen action.
    await tester.tap(find.widgetWithText(FilledButton, 'Duplicate'));
    await tester.pump();
    expect(busyLabel, findsOneWidget);
    slow.complete();
    await tester.pumpAndSettle();
    expect(versions.created, [
      (
        'Midnight Ferry - bridge',
        'bridge',
        'Versions/Midnight Ferry v1/Midnight Ferry v1.rpp',
      ),
    ]);
  });

  testWidgets('refuses the name of another version', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    await tester.tap(find.byTooltip('Rename…'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Name of the folder and project'),
      'Midnight Ferry v2',
    );
    await tester.pumpAndSettle();
    expect(find.text('A version already has this name'), findsOne);
    await tester.enterText(
      find.widgetWithText(TextField, 'Name of the folder and project'),
      'Backups',
    );
    await tester.pumpAndSettle();
    expect(find.text('This name is reserved by ReaHarvest'), findsOne);

    await tester.enterText(
      find.widgetWithText(TextField, 'Name of the folder and project'),
      'intro',
    );
    // An adopted version keeps a label.
    await tester.enterText(find.widgetWithText(TextField, 'Label'), ' ');
    await tester.pump();
    expect(find.text('A label is required'), findsOne);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Rename'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.widgetWithText(TextField, 'Label'), 'first');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();
    expect(versions.edited, [
      ('Versions/Midnight Ferry v1/Midnight Ferry v1.rpp', 'intro', 'first'),
    ]);
  });

  testWidgets('sets the status and deletes a version', (tester) async {
    final reaperOpen = ValueNotifier(true);
    await pumpApp(tester, titles: demoTitles(), reaperOpen: reaperOpen);
    await openMidnightFerry(tester);
    await tester.tap(find.text('Change status'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mixing').last);
    await tester.pumpAndSettle();
    expect(versions.statuses, [
      ('Versions/Midnight Ferry v1/Midnight Ferry v1.rpp', 'mixing'),
    ]);

    await tester.tap(find.text('Move to the trash'));
    await tester.pumpAndSettle();
    expect(find.text('Move “Midnight Ferry v1” to the trash?'), findsOne);
    await tester.tap(find.text('Move to the trash').last);
    await tester.pumpAndSettle();
    expect(find.text('REAPER is open'), findsOne);
    reaperOpen.value = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(versions.trashed, [
      'Versions/Midnight Ferry v1/Midnight Ferry v1.rpp',
    ]);
  });

  testWidgets('adds and removes the tags of a title', (tester) async {
    final titles = demoTitles();
    final ferry = titles.firstWhere((t) => titleName(t) == 'Midnight Ferry');
    await pumpApp(
      tester,
      titles: [
        for (final t in titles)
          if (t == ferry)
            Title(
              id: t.id,
              libraryId: t.libraryId,
              path: t.path,
              levels: t.levels,
              tags: const ['live'],
              versions: t.versions,
              versionStatuses: t.versionStatuses,
            )
          else
            t,
      ],
    );
    await openMidnightFerry(tester);
    expect(find.widgetWithText(Pill, 'live'), findsOne);

    // The field shows after a click on the "+".
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('Add a tag'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Add a tag'),
      'Mix 2',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(versions.tagged, ['+Mix 2']);

    // Removing a shared tag asks first.
    await tester.tap(find.byTooltip('Remove the tag live'));
    await tester.pumpAndSettle();
    expect(find.text('Remove the tag “live”?'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(versions.tagged, ['+Mix 2']);

    await tester.tap(find.byTooltip('Remove the tag live'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(versions.tagged, ['+Mix 2', '-live']);
  });

  testWidgets('the field adding a tag keeps the focus, hides on Escape', (
    tester,
  ) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    await tester.tap(find.byTooltip('Add a tag'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Add a tag');
    await tester.enterText(field, 'Mix 2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(versions.tagged, ['+Mix 2']);
    // Enter keeps the focus in the field, ready for another tag.
    expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('Add a tag'), findsOne);
  });

  testWidgets('a click outside hides the field adding a tag', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    await tester.tap(find.byTooltip('Add a tag'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Add a tag'), findsOne);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  group('issues of a version and of a title (#84)', () {
    const project =
        'Sample Artist/Album 2/Midnight Ferry/'
        'Versions/Midnight Ferry v1/Midnight Ferry v1.rpp';

    LibraryIssue issue(ReportKind kind, String path, [String? detail]) => (
      library: demoLibrary.id,
      source: RootKind.workspace,
      kind: kind,
      item: ReportItem(path, detail),
    );

    /// The demo titles, [change] applied to Midnight Ferry.
    List<Title> titles(Title Function(Title) change) => [
      for (final t in demoTitles())
        t.levels['title'] == 'Midnight Ferry' ? change(t) : t,
    ];

    Title readOnly(Title t) => Title(
      id: t.id,
      libraryId: t.libraryId,
      path: t.path,
      levels: t.levels,
      versions: t.versions,
      versionStatuses: t.versionStatuses,
      source: RootKind.repository,
    );

    Title withoutFolder(Title t) => Title(
      id: t.id,
      libraryId: t.libraryId,
      path: t.path,
      levels: t.levels,
      versions: [
        for (final v in t.versions)
          Version(
            fileName: v.fileName,
            modified: v.modified,
            size: v.size,
            metadata: v.metadata,
          ),
      ],
      versionStatuses: t.versionStatuses,
    );

    final media = issue(
      ReportKind.mediaOutsideVersion,
      project,
      '../shared/kick.wav\nsnare.wav',
    );
    final render = issue(ReportKind.renderFileForm, project, 'D:/Export');

    testWidgets('no section without issues', (tester) async {
      await pumpApp(tester, titles: demoTitles());
      await openMidnightFerry(tester);
      expect(find.text('ISSUES'), findsNothing);
    });

    testWidgets('are shown with their details, hints and actions', (
      tester,
    ) async {
      await pumpApp(
        tester,
        titles: demoTitles(),
        versionIssues: [
          media,
          issue(ReportKind.missingMedia, project, 'gone.wav'),
          issue(ReportKind.externalMedia, project, 'C:/loop.wav'),
          issue(ReportKind.referencedByPlugin, project),
        ],
      );
      await openMidnightFerry(tester);
      expect(find.text('ISSUES'), findsOne);
      expect(find.text('Media outside the version folder'), findsOne);
      expect(find.text('../shared/kick.wav'), findsOne);
      expect(find.text('snare.wav'), findsOne);
      expect(find.text('Media not found'), findsOne);
      expect(find.textContaining('locate them from REAPER'), findsOne);
      expect(find.textContaining('copy them into the Media'), findsOne);
      // The other kinds have no action.
      expect(find.text('Organize the media of this version…'), findsOne);
      expect(find.text('Render into Renders'), findsNothing);
    });

    testWidgets('the media of the version are organized after a preview', (
      tester,
    ) async {
      await pumpApp(
        tester,
        titles: demoTitles(),
        versionIssues: [
          issue(ReportKind.recordPathNotMedia, project, 'audio-files'),
        ],
      );
      await openMidnightFerry(tester);
      await tester.tap(find.text('Organize the media of this version…'));
      await tester.pumpAndSettle();
      // The title of the preview and its button.
      expect(find.text('Organize the media of this version'), findsNWidgets(2));
      // Cancelled: nothing runs.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(migration.fixed, isEmpty);

      await tester.tap(find.text('Organize the media of this version…'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Organize the media of this version'),
      );
      await tester.pumpAndSettle();
      final (library, fixes) = migration.fixed.single;
      expect(library, demoLibrary.id);
      expect(fixes.single, isA<OrganizeVersionMedia>());
      expect(fixes.single.path, project.substring(0, project.lastIndexOf('/')));
      expect(fixes.single.versions.single.source, project);
    });

    testWidgets('the fixes wait for REAPER to be closed', (tester) async {
      final reaperOpen = ValueNotifier(true);
      await pumpApp(
        tester,
        titles: demoTitles(),
        reaperOpen: reaperOpen,
        versionIssues: [media, render],
      );
      await openMidnightFerry(tester);
      await tester.tap(find.text('Render into Renders'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Render into Renders'),
      );
      await tester.pumpAndSettle();
      expect(find.text('REAPER is open'), findsOne);
      reaperOpen.value = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(versions.rendered, [
        'Versions/Midnight Ferry v1/Midnight Ferry v1.rpp',
      ]);
    });

    testWidgets('the render target is set in the version folder only', (
      tester,
    ) async {
      await pumpApp(tester, titles: demoTitles(), versionIssues: [render]);
      await openMidnightFerry(tester);
      expect(find.text('Organize the media of this version…'), findsNothing);
      await tester.tap(find.text('Render into Renders'));
      await tester.pumpAndSettle();
      // The dialog tells the current target and the new one; cancelled,
      // nothing is written (a single call below).
      expect(find.textContaining('from D:/Export to Renders'), findsOne);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Render into Renders'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, 'Render into Renders'),
      );
      await tester.pumpAndSettle();
      expect(versions.rendered, hasLength(1));
    });

    testWidgets('no render target fix when versions share the folder', (
      tester,
    ) async {
      Title shared(Title t) => Title(
        id: t.id,
        libraryId: t.libraryId,
        path: t.path,
        levels: t.levels,
        versions: [
          for (final v in t.versions)
            Version(
              fileName: v.fileName,
              modified: v.modified,
              size: v.size,
              folder: t.versions.first.folder,
              metadata: v.metadata,
            ),
        ],
        versionStatuses: t.versionStatuses,
      );
      await pumpApp(tester, titles: titles(shared), versionIssues: [render]);
      await openMidnightFerry(tester);
      expect(find.text('ISSUES'), findsOne);
      expect(find.text('Render into Renders'), findsNothing);
    });

    testWidgets('no media fix outside a version folder', (tester) async {
      await pumpApp(
        tester,
        titles: titles(withoutFolder),
        versionIssues: [media],
      );
      await openMidnightFerry(tester);
      expect(find.text('ISSUES'), findsOne);
      expect(find.text('Organize the media of this version…'), findsNothing);
    });

    testWidgets('no render target fix outside a version folder', (
      tester,
    ) async {
      await pumpApp(
        tester,
        titles: titles(withoutFolder),
        versionIssues: [render],
      );
      await openMidnightFerry(tester);
      expect(find.text('ISSUES'), findsOne);
      expect(find.text('Render into Renders'), findsNothing);
    });

    testWidgets('no fix for a read only title', (tester) async {
      await pumpApp(
        tester,
        titles: titles(readOnly),
        versionIssues: [media, render],
      );
      await openMidnightFerry(tester);
      expect(find.text('ISSUES'), findsOne);
      expect(find.text('Organize the media of this version…'), findsNothing);
      expect(find.text('Render into Renders'), findsNothing);
    });

    testWidgets('no fix for a version to adopt', (tester) async {
      const glass =
          'Sample Artist/Album 1/Glass Garden/'
          'Versions/Glass Garden v1/Glass Garden v1.rpp';
      await pumpApp(
        tester,
        titles: demoTitles(),
        versionIssues: [issue(ReportKind.renderFileForm, glass), media],
      );
      await tester.tap(find.text('Glass Garden'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(Overview),
          matching: find.byTooltip('Open detail'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ISSUES'), findsOne);
      expect(find.text('Render into Renders'), findsNothing);
    });

    testWidgets('the header has no line without issues of the title', (
      tester,
    ) async {
      await pumpApp(tester, titles: demoTitles(), titleIssues: [media]);
      await openMidnightFerry(tester);
      expect(find.text('Open To sort'), findsNothing);
    });

    testWidgets('the header lists the issues of the title and opens To sort', (
      tester,
    ) async {
      await pumpApp(
        tester,
        titles: demoTitles(),
        titleIssues: [
          issue(
            ReportKind.projectInTitleFolder,
            'Sample Artist/Album 2/Midnight Ferry/loose.rpp',
          ),
          issue(
            ReportKind.projectInTitleFolder,
            'Sample Artist/Album 2/Midnight Ferry/other.rpp',
          ),
          // A version project: told by its own pane.
          media,
        ],
      );
      await openMidnightFerry(tester);
      expect(find.text('Projects outside a version folder'), findsOne);
      expect(find.text('Media outside the version folder'), findsNothing);
      await tester.tap(find.text('Open To sort'));
      await tester.pumpAndSettle();
      expect(find.byType(ToSortPage), findsOne);
    });
  });

  testWidgets('keeps only one version after one confirmation', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    await tester.tap(find.text('Keep only these versions…'));
    await tester.pumpAndSettle();
    expect(find.text('Keep only these versions?'), findsOne);
    expect(
      find.text(
        'The 4 other versions of this title are moved to its trash, with '
        'their folders.',
      ),
      findsOne,
    );
    await tester.tap(find.text('Move the others to the trash'));
    await tester.pumpAndSettle();
    expect(versions.keptOnly, [
      'Versions/Midnight Ferry v1/Midnight Ferry v1.rpp',
    ]);
    expect(find.text('Other versions moved to the trash'), findsOne);
  });

  testWidgets('offers to keep only a version among several', (tester) async {
    final single = demoTitles().first;
    expect(single.versions, hasLength(1));
    await pumpApp(tester, titles: [single]);
    await tester.tap(find.text(single.levels['title']!));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Move to the trash'), findsOne);
    expect(find.text('Keep only these versions…'), findsNothing);
  });

  testWidgets('keeps only the versions checked', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    await tester.tap(find.text('Keep only these versions…'));
    await tester.pumpAndSettle();
    Finder action() =>
        find.widgetWithText(FilledButton, 'Move the others to the trash');
    // The last version checked stays checked.
    await tester.tap(find.text('Midnight Ferry v1'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(action()).onPressed, isNotNull);
    // Every version checked: nothing to move.
    for (final n in [2, 3, 4, 5]) {
      await tester.tap(find.text('Midnight Ferry v$n'));
      await tester.pumpAndSettle();
    }
    expect(tester.widget<FilledButton>(action()).onPressed, isNull);
    await tester.tap(find.text('Midnight Ferry v3'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'The other version of this title is moved to its trash, with its '
        'folder.',
      ),
      findsOne,
    );
    await tester.tap(action());
    await tester.pumpAndSettle();
    expect(versions.keptOnly, hasLength(4));
    expect(
      versions.keptOnly,
      isNot(contains('Versions/Midnight Ferry v3/Midnight Ferry v3.rpp')),
    );

    await tester.tap(find.text('Keep only these versions…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(versions.keptOnly, hasLength(4));
  });

  testWidgets('moves a title to another position of its library', (
    tester,
  ) async {
    final reaperOpen = ValueNotifier(false);
    await pumpApp(tester, titles: demoTitles(), reaperOpen: reaperOpen);
    await openMidnightFerry(tester);
    final path = demoTitles()
        .firstWhere((t) => titleName(t) == 'Midnight Ferry')
        .path;
    await tester.tap(find.text('Move…'));
    await tester.pumpAndSettle();
    expect(find.text('Move the title'), findsOne);
    // Filled with the current position: nothing to move yet.
    Finder action() => find.widgetWithText(FilledButton, 'Move');
    expect(tester.widget<FilledButton>(action()).onPressed, isNull);
    expect(find.text('This level will be created'), findsNothing);
    // The name of the title is not asked: moving is not renaming.
    expect(find.widgetWithText(TextField, 'Midnight Ferry'), findsNothing);
    expect(find.byType(LevelField), findsNWidgets(2));

    await tester.enterText(
      find.widgetWithText(TextField, 'Sample Artist'),
      'New Artist',
    );
    await tester.pumpAndSettle();
    // Nothing is known under the new artist: the levels below are new too.
    expect(find.text('This level will be created'), findsNWidgets(2));
    await tester.tap(action());
    await tester.pumpAndSettle();
    expect(versions.moved, [
      (path, path.replaceFirst('Sample Artist', 'New Artist')),
    ]);
    expect(find.text('Title moved'), findsOne);
  });

  testWidgets('moves a title with an unassigned level, or cancels', (
    tester,
  ) async {
    final titles = demoTitles();
    final ferry = titles.firstWhere((t) => titleName(t) == 'Midnight Ferry');
    await pumpApp(
      tester,
      titles: [
        for (final t in titles)
          if (t == ferry)
            Title(
              id: t.id,
              libraryId: t.libraryId,
              path: 'Sample Artist/_UNASSIGNED/Midnight Ferry',
              levels: t.levels,
              versions: t.versions,
              versionStatuses: t.versionStatuses,
            )
          else
            t,
      ],
    );
    await openMidnightFerry(tester);
    await tester.tap(find.text('Move…'));
    await tester.pumpAndSettle();
    // The unassigned folder is an empty level.
    expect(find.widgetWithText(TextField, '_UNASSIGNED'), findsNothing);
    // The position unchanged, whatever the case of the folder: no move.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Move'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.widgetWithText(TextField, 'Album'), 'Single');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await tester.pumpAndSettle();
    expect(versions.moved, [
      (
        'Sample Artist/_UNASSIGNED/Midnight Ferry',
        'Sample Artist/Single/Midnight Ferry',
      ),
    ]);

    await tester.tap(find.text('Move…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Move the title'), findsNothing);
    expect(versions.moved, hasLength(1));
  });

  testWidgets('does not offer to move a title of a one-level layout', (
    tester,
  ) async {
    await pumpApp(
      tester,
      titles: demoTitles(),
      indexed: {
        demoLibrary.id: Library(
          id: demoLibrary.id,
          mode: LibraryMode.local,
          layout: Layout(const [LayoutLevel('title')]),
        ),
      },
    );
    await openMidnightFerry(tester);
    expect(find.text('Move…'), findsNothing);
  });

  testWidgets('does not offer to move a title of a free tree', (tester) async {
    await pumpApp(
      tester,
      titles: demoTitles(),
      indexed: {
        demoLibrary.id: Library(
          id: demoLibrary.id,
          mode: LibraryMode.local,
          layout: null,
        ),
      },
    );
    await openMidnightFerry(tester);
    expect(find.text('Move…'), findsNothing);
  });

  testWidgets('a duplicate opens in REAPER afterwards when asked', (
    tester,
  ) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    createdFile = 'Versions/Midnight Ferry v2/Midnight Ferry v2.rpp';
    addTearDown(() => createdFile = null);
    await tester.tap(find.text('Duplicate…'));
    await tester.pumpAndSettle();
    expect(find.text('Duplicate the version'), findsOne);
    // Off by default; the choice is saved with the duplicate.
    expect(find.text('Open in REAPER afterwards'), findsOne);
    await tester.tap(find.text('Open in REAPER afterwards'));
    await tester.enterText(find.widgetWithText(TextField, 'Label'), 'bridge');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Duplicate'));
    await tester.pumpAndSettle();
    expect(settings.saved.last.openAfterDuplicate, isTrue);
    expect(reaper.opened, ['Versions/Midnight Ferry v2/Midnight Ferry v2.rpp']);

    // Remembered, and not offered for another source.
    await tester.tap(find.text('New version'));
    await tester.pumpAndSettle();
    expect(find.text('Open in REAPER afterwards'), findsNothing);
    await tester.tap(find.textContaining('Copy of'));
    await tester.pumpAndSettle();
    final box = find.widgetWithText(CheckRow, 'Open in REAPER afterwards');
    expect(tester.widget<CheckRow>(box).value, isTrue);
  });

  testWidgets('a duplicate made stays made when the choice is not saved', (
    tester,
  ) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    createdFile = 'Versions/Midnight Ferry v2/Midnight Ferry v2.rpp';
    addTearDown(() => createdFile = null);
    await tester.tap(find.text('Duplicate…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open in REAPER afterwards'));
    await tester.enterText(find.widgetWithText(TextField, 'Label'), 'bridge');
    await tester.pumpAndSettle();
    settings.failing = true;
    await tester.tap(find.widgetWithText(FilledButton, 'Duplicate'));
    await tester.pumpAndSettle();
    // The duplicate is made and opened, the dialog closed, the failure told.
    expect(versions.created, hasLength(1));
    expect(reaper.opened, ['Versions/Midnight Ferry v2/Midnight Ferry v2.rpp']);
    expect(find.text('Duplicate the version'), findsNothing);
    expect(find.textContaining('disk full'), findsOne);
  });

  testWidgets('shows the figures of a title', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    expect(find.text('FX'), findsOne);
    expect(find.text('MISSING'), findsOne);
    await tester.tap(find.text('FIGURES'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Total · '), findsOne);
    expect(find.textContaining('Project · '), findsOne);
    expect(find.textContaining('Trash · '), findsOne);
    expect(find.textContaining('backup points'), findsOne);
    expect(find.textContaining('versions in the trash'), findsOne);
    expect(find.textContaining('not adopted'), findsOne);
    expect(find.textContaining('assets'), findsOne);
  });

  testWidgets('shows the trash of a title', (tester) async {
    await pumpApp(tester, titles: demoTitles());
    await openMidnightFerry(tester);
    await tester.tap(find.text('TRASH'));
    await tester.pumpAndSettle();
    expect(find.text('Empty the trash'), findsOne);
    // Version folders and assets, a folder by the size of its files.
    expect(find.text('old take'), findsOne);
    expect(find.byIcon(Icons.folder_outlined), findsOne);
    expect(find.textContaining('3.0 MB'), findsWidgets);
    expect(find.text('score.pdf'), findsOne);
    expect(find.textContaining('2.0 KB'), findsWidgets);

    await tester.tap(find.text('Empty the trash'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 items permanently?'), findsOne);
    await tester.tap(find.text('Empty the trash').last);
    await tester.pumpAndSettle();
    expect(versions.purged, [
      [
        'Sample Artist/Album 2/Midnight Ferry/.trash/old take',
        'Sample Artist/Album 2/Midnight Ferry/.trash/score.pdf',
      ],
    ]);
    expect(find.text('Deleted permanently'), findsOne);
  });

  testWidgets('opens the title cards of To sort from its counter', (
    tester,
  ) async {
    const title = LayoutLevel('title');
    final library = Library(
      id: band.id,
      mode: LibraryMode.local,
      layout: Layout.classic(),
    );
    await pumpApp(
      tester,
      titles: demoTitles(),
      issues: [
        (
          library: band.id,
          source: RootKind.workspace,
          kind: ReportKind.titleTooHigh,
          item: const ReportItem.misplaced(
            'Artist/Old',
            level: title,
            target: 'Artist/_Unassigned/Old',
          ),
        ),
      ],
      toSort: [
        (
          entry: band,
          source: RootKind.workspace,
          library: library,
          scan: ScanResult(
            candidates: [
              ScanCandidate(
                root: 'Artist/Old',
                versions: [
                  Version(
                    fileName: 'v1/v1.rpp',
                    modified: DateTime(2026),
                    size: 0,
                  ),
                ],
                issues: const Report({
                  ReportKind.titleTooHigh: [
                    ReportItem.misplaced(
                      'Artist/Old',
                      level: title,
                      target: 'Artist/_Unassigned/Old',
                    ),
                  ],
                }),
              ),
            ],
          ),
        ),
      ],
    );
    await tester.tap(find.text('TO SORT // 1'));
    await tester.pumpAndSettle();

    expect(find.text('Old'), findsOne);
    expect(find.text('Titles placed too high · 1'), findsOne);
    await tester.tap(find.text('Fix…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix 1 item').last);
    await tester.pumpAndSettle();
    expect('${migration.fixed.single.$2.single}', '''
organizeTitle Artist/Old -> Artist/_Unassigned/Old
  Artist/Old/v1/v1.rpp -> v1, v1''');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Old'), findsNothing);
  });

  testWidgets('uses French when chosen', (tester) async {
    await pumpApp(tester, language: 'fr');
    expect(find.text('Votre bibliothèque est vide'), findsOneWidget);
  });

  test('aurora colors are stable per title and differ between titles', () {
    expect(AuroraPalette.of('01JC1'), AuroraPalette.of('01JC1'));
    expect(
      AuroraPalette.of('01JC1').lights.first,
      isNot(AuroraPalette.of('01JC2').lights.first),
    );
  });

  test('every known values problem has a label', () {
    final l10n = lookupAppLocalizations(const Locale('fr'));
    expect(
      {
        for (final problem in KnownValuesProblem.values)
          knownValuesProblemLabel(l10n, problem),
      },
      hasLength(KnownValuesProblem.values.length - 1),
      reason: 'tooDeep and duplicate share a label',
    );
  });

  group('library views', () {
    List<Title> tagged() => [
      for (final (i, t) in demoTitles().take(4).indexed)
        Title(
          id: t.id,
          libraryId: t.libraryId,
          path: t.path,
          levels: t.levels,
          tags: i == 0 ? const ['live', 'standard tuning'] : const [],
          versions: t.versions,
          versionStatuses: t.versionStatuses,
        ),
    ];

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(ReaHarvestApp)));

    testWidgets('a scan without titles yet shows no empty message', (
      tester,
    ) async {
      await pumpApp(tester);
      final scans = containerOf(tester).read(scanActiveProvider.notifier);
      final done = Completer<void>();
      final running = scans.counted(() => done.future);
      await tester.pumpAndSettle();
      expect(find.text('Scanning the libraries…'), findsOneWidget);
      expect(find.text('Your library is empty'), findsNothing);

      done.complete();
      await running;
      await tester.pumpAndSettle();
      expect(find.text('Scanning the libraries…'), findsNothing);
      expect(find.text('Your library is empty'), findsOneWidget);
    });

    testWidgets('the titles stay shown during a scan', (tester) async {
      await pumpApp(tester, titles: demoTitles());
      final done = Completer<void>();
      final running = containerOf(tester)
          .read(scanActiveProvider.notifier)
          .counted(() => done.future);
      await tester.pumpAndSettle();
      expect(find.byType(TitleCard), findsWidgets);
      expect(find.text('Scanning the libraries…'), findsNothing);
      done.complete();
      await running;
    });

    testWidgets('the card shows the figures and the tags', (tester) async {
      await pumpApp(tester, titles: tagged());
      expect(find.text('LIVE'), findsNothing);
      expect(find.text('live'), findsOneWidget);
      expect(find.text('standard tuning'), findsOneWidget);
      expect(find.textContaining('72 BPM'), findsOneWidget);
    });

    testWidgets('the setting hides the tags', (tester) async {
      await pumpApp(tester, titles: tagged());
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(LightSwitch).first);
      await tester.pumpAndSettle();
      expect(settings.saved.last.showTags, isFalse);
      expect(find.text('live'), findsNothing);
    });

    testWidgets('the list has the columns in order, with the tags', (
      tester,
    ) async {
      await pumpApp(
        tester,
        titles: tagged(),
        navigation: const NavigationSettings(displayMode: DisplayMode.list),
      );
      final headers = [
        for (final w in tester.widgetList<Text>(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_HeaderCell',
            ),
            matching: find.byType(Text),
          ),
        ))
          w.data,
      ];
      expect(headers, [
        'TITLE',
        'ARTIST',
        'ALBUM',
        'VERSIONS',
        'BPM',
        'STATUS',
        'TAGS',
        'MODIFIED',
      ]);
      expect(find.text('live'), findsOneWidget);
    });

    /// Titles with versions and one without.
    List<Title> withEmpty() => [
      ...tagged(),
      Title(
        id: const NodeId('empty'),
        libraryId: demoLibrary.id,
        path: 'Sample Artist/Album 1/Empty',
        levels: const {
          'artist': 'Sample Artist',
          'album': 'Album 1',
          'title': 'Empty',
        },
      ),
    ];

    /// The right edges of the cells of every row, by cell: the same on every
    /// row, empty cell or not.
    void expectAligned(WidgetTester tester) {
      final trails = tester
          .widgetList<StatusTrail>(find.byType(StatusTrail))
          .length;
      expect(trails, 5);
      final lefts = {
        for (final e in find.byType(StatusTrail).evaluate())
          tester.getTopLeft(find.byWidget(e.widget)).dx,
      };
      expect(lefts, hasLength(1));
      final actions = {
        for (final e in find.byType(TitleActions).evaluate())
          tester.getTopRight(find.byWidget(e.widget)).dx,
      };
      expect(actions, hasLength(1));
    }

    testWidgets(
      'the list keeps its columns aligned for a title without versions',
      (tester) async {
        await pumpApp(
          tester,
          titles: withEmpty(),
          navigation: const NavigationSettings(displayMode: DisplayMode.list),
        );
        expectAligned(tester);
        // The versions column too: the figures end at the same x.
        final ends = {
          for (final t in withEmpty())
            tester
                .getTopRight(
                  find
                      .descendant(
                        of: find.widgetWithText(TitleRow, titleName(t)),
                        matching: find.text('${t.versions.length}'),
                      )
                      .first,
                )
                .dx,
        };
        expect(ends, hasLength(1));
      },
    );

    testWidgets(
      'the tree keeps its columns aligned for a title without versions',
      (tester) async {
        await pumpApp(
          tester,
          titles: withEmpty(),
          navigation: const NavigationSettings(displayMode: DisplayMode.tree),
        );
        expectAligned(tester);
        final l10n = lookupAppLocalizations(const Locale('en'));
        final ends = {
          for (final t in withEmpty())
            tester
                .getTopRight(
                  find.descendant(
                    of: find.widgetWithText(TitleRow, titleName(t)),
                    matching: find.text(l10n.versionCount(t.versions.length)),
                  ),
                )
                .dx,
        };
        expect(ends, hasLength(1));
      },
    );

    testWidgets('the list of a free tree has no level column', (tester) async {
      final library = Library(
        id: demoLibrary.id,
        mode: LibraryMode.local,
        layout: null,
      );
      await pumpApp(
        tester,
        titles: [
          Title(
            id: const NodeId('riff'),
            libraryId: library.id,
            path: '',
            levels: const {'title': 'Riff'},
          ),
        ],
        indexed: {library.id: library},
        navigation: const NavigationSettings(displayMode: DisplayMode.list),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Riff'), findsOneWidget);
      expect(find.text('ARTIST'), findsNothing);
    });

    testWidgets('the empty values come last in both directions', (
      tester,
    ) async {
      await pumpApp(
        tester,
        titles: withEmpty(),
        navigation: const NavigationSettings(displayMode: DisplayMode.list),
      );
      double top(String name) => tester.getTopLeft(find.text(name)).dy;
      final others = [for (final t in tagged()) titleName(t)];
      for (final header in ['BPM', 'MODIFIED', 'STATUS']) {
        // Ascending, then descending.
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.text(header).last);
          await tester.pumpAndSettle();
          for (final name in others) {
            expect(top('Empty'), greaterThan(top(name)), reason: '$header $i');
          }
        }
      }
    });

    testWidgets('the tree counts the children of every level', (tester) async {
      await pumpApp(
        tester,
        titles: tagged(),
        navigation: const NavigationSettings(displayMode: DisplayMode.tree),
      );
      // Two artists with one album each, which holds two titles each.
      expect(find.text('1 album'), findsNWidgets(2));
      expect(find.text('2 titles'), findsNWidgets(2));
      expect(find.text('live'), findsOneWidget);
    });
  });
}
