import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/ui/library/title_card.dart';
import 'package:reaharvest/ui/library_setup/first_run_wizard.dart';
import 'package:reaharvest/ui/to_sort/to_sort_page.dart';
import 'package:reaharvest/ui/to_sort/version_fields.dart';
import 'package:reaharvest/window_shown.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart' show xxh3Hasher;
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'harness.dart';

/// [text] as UTF-16LE bytes.
List<int> utf16le(String text) => [
  for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
];

/// Migration fixes proposed per title candidate by the scan and run as a
/// batch, the inventory check passing (SPEC §5.8 step 4, #148): a title
/// organized into version folders (a project below a version folder, a
/// status subfolder), a title placed too high moved to its position, a
/// loose project moved into a title from its card (#149); the leftovers of
/// a title cleaned into its `Unsorted/` (#304); every project opens with no
/// new missing media. `flutter test integration_test/migration_fixes_test.dart
/// -d windows`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUp(() => h = Harness());

  tearDown(() => h.dispose());

  const lost = 'Files missing or changed since the inventory';

  testWidgets('organizes the titles as proposed by the scan', (tester) async {
    for (final path in [
      'Band/Artist/Album/Song/Versions/v1/v1.rpp',
      // A project below a version folder, and one in a status subfolder.
      'Band/Artist/Album/Song/Versions/v1/Alice/take.rpp',
      'Band/Artist/Album/Song/mixing/final.rpp',
      // A title right under its artist.
      'Band/Artist/Lonely/Versions/v1/v1.rpp',
    ]) {
      h.copyCleanProject(path);
    }
    h.copyFixture('render-file.rpp', 'Band/Artist/Album/loose.rpp');
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    final id = h.settings.libraries.single.id;
    final library = h.container.read(indexedLibrariesProvider)[id]!;
    final result = h.container.read(localIndexProvider).scanResult(id)!;

    // One fix per candidate with a problem of its folders or position.
    final fixes = [
      for (final candidate in result.candidates)
        if (candidate.root == 'Artist/Album/Song' ||
            candidate.root == 'Artist/Lonely')
          proposeFix(
            candidate,
            library,
            nodes: result.nodes,
            statusLabels: {for (final s in Title.defaultStatuses) s: s},
          ),
    ];
    expect(
      [for (final f in fixes) '${f.path} -> ${f.target}'],
      [
        'Artist/Album/Song -> Artist/Album/Song',
        'Artist/Lonely -> Artist/_Unassigned/Lonely',
      ],
    );
    await runFixes(tester, h, id, fixes);
    // The title placed too high, and the status subfolder holding one
    // project: its version folder.
    final counts = await reportCounts(tester);
    expect(counts['Folders moved'], 2);
    expect(counts['Projects moved into their version folder'], 1);
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');

    const song = 'Band/Artist/Album/Song';
    for (final path in [
      '$song/Versions/v1/v1.rpp',
      '$song/Versions/v1/Media/01-261108_1921.wav',
      '$song/Versions/take/take.rpp',
      '$song/Versions/take/Media/01-261108_1921.wav',
      '$song/Versions/final/final.rpp',
      '$song/Versions/final/Media/02-261108_1921.wav',
      'Band/Artist/_Unassigned/Lonely/Versions/v1/v1.rpp',
    ]) {
      expect(File(h.path(path)).existsSync(), isTrue, reason: path);
    }
    // The status of its subfolder, in the node file of the title.
    final node = await tester.runAsync(
      () =>
          readNodeFile(MountedFolderStorage(h.path('Band')), song.substring(5)),
    );
    expect(node!.versionStatuses.values, ['mixing']);
    expect(node.versionLabels.values, unorderedEquals(['v1', 'take', 'final']));

    // A loose project moved into the title from its card: "Move this
    // project…" (#149), its label set first.
    await tester.tap(find.textContaining('TO SORT //'));
    await tester.pumpAndSettle();
    final loose = find.ancestor(
      of: find.text('loose.rpp'),
      matching: find.byType(VersionFields),
    );
    await showToSort(tester, loose);
    await tester.enterText(
      find.descendant(of: loose, matching: find.byType(TextField)).first,
      'Loose take',
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: loose,
        matching: find.byTooltip('Move this project…'),
      ),
    );
    await tester.pumpAndSettle();
    for (final (level, value) in [
      ('Artist', 'Artist'),
      ('Album', 'Album'),
      ('Title', 'Song'),
    ]) {
      await tester.enterText(dialogField(level), value);
      await tester.pumpAndSettle();
    }
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Fix…'),
      ),
    );
    await tester.pumpAndSettle();
    final before = h.tasks.length;
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Fix 1 item'),
      ),
    );
    await waitFor(
      tester,
      () => h.tasks.length > before && !h.tasks[before].isRunning,
      reason: 'move done',
    );
    final moved = await reportCounts(tester);
    expect(moved['Projects moved into their version folder'], 1);
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');
    expect(
      File(h.path('$song/Versions/Loose take/loose.rpp')).existsSync(),
      isTrue,
    );

    // Rescanned: the projects are versions of their title, none missing a
    // media, nothing left to sort for them.
    final index = h.container.read(localIndexProvider);
    expect(index.issues(kind: ReportKind.missingMedia), isEmpty);
    expect(index.issues(kind: ReportKind.projectInTitleFolder), isEmpty);
    expect(index.issues(kind: ReportKind.titleTooHigh), isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.widgetWithText(TitleCard, 'Song'),
        matching: find.textContaining('VER 4'),
      ),
      findsOne,
    );
    expect(find.widgetWithText(TitleCard, 'Lonely'), findsOne);
  });

  testWidgets('versions at any depth: member and status proposed by name, '
      'organized into Versions (#295)', (tester) async {
    const song = 'Band/Artist/Album/Song';
    for (final path in [
      '$song/Drafting/Goyo/v1/x.rpp',
      // `Recording` is a status: the first match, before `Mixing`.
      '$song/Recording/Mixing/y.rpp',
      // Nothing matches: `Goy` is not `Goyo`, `Mix` not `mixing`.
      '$song/Misc/Goy/Mix/z.rpp',
    ]) {
      h.copyCleanProject(path);
    }
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    final id = h.settings.libraries.single.id;
    const goyo = Member(MemberId('goyo'), 'Goyo');
    final library = h.container.read(indexedLibrariesProvider)[id]!.withMembers(
      const [goyo],
    );
    final result = h.container.read(localIndexProvider).scanResult(id)!;

    // One candidate holding the three, each project outside `Versions/`;
    // no issue for the folders in between.
    final candidate = result.candidates.single;
    expect(candidate.versions.map((v) => v.fileName), [
      'Drafting/Goyo/v1/x.rpp',
      'Misc/Goy/Mix/z.rpp',
      'Recording/Mixing/y.rpp',
    ]);
    expect(candidate.issues.items.keys, [ReportKind.projectInTitleFolder]);
    final fix = proposeFix(
      candidate,
      library,
      nodes: result.nodes,
      statusLabels: {for (final s in Title.defaultStatuses) s: s},
    );
    expect(
      [
        for (final v in fix.versions)
          [v.label, v.owner?.value, v.ownerFolder, v.status, v.statusFolder],
      ],
      [
        ['x', 'goyo', 'Artist/Album/Song/Drafting/Goyo', null, null],
        ['z', null, null, null, null],
        ['y', null, null, 'recording', 'Artist/Album/Song/Recording'],
      ],
    );

    await runFixes(tester, h, id, [fix]);
    final counts = await reportCounts(tester);
    expect(counts['Projects moved into their version folder'], 3);
    expect(counts['Members set from the name of a folder'], 1);
    expect(counts['Statuses set from the name of a folder'], 1);
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');

    for (final path in [
      '$song/Versions/x/x.rpp',
      '$song/Versions/x/Media/01-261108_1921.wav',
      '$song/Versions/y/y.rpp',
      '$song/Versions/z/z.rpp',
    ]) {
      expect(File(h.path(path)).existsSync(), isTrue, reason: path);
    }
    final node = await tester.runAsync(
      () =>
          readNodeFile(MountedFolderStorage(h.path('Band')), song.substring(5)),
    );
    expect(node!.versionOwners.values, ['goyo']);
    expect(node.versionStatuses.values, ['recording']);
    // Rescanned: nothing left to sort in the title.
    expect(
      h.container
          .read(localIndexProvider)
          .issues(kind: ReportKind.projectInTitleFolder),
      isEmpty,
    );
  });

  testWidgets('moves the other files of a title into its Assets', (
    tester,
  ) async {
    const song = 'Band/Artist/Album/Song';
    final project = File(h.copyCleanProject('$song/Versions/v1/v1.rpp'));
    for (final path in [
      '$song/score.pdf',
      '$song/Versions/v1/notes/lyrics.txt',
    ]) {
      File(h.path(path))
        ..createSync(recursive: true)
        ..writeAsStringSync(path);
    }
    // Two files named only by a plugin state of the project (#96), once as
    // UTF-8 and once as UTF-16LE: the state is built here, no fixture holds
    // a plugin storing a path.
    final eol = project.readAsStringSync().contains('\r\n') ? '\r\n' : '\n';
    final state = [
      '    <FXCHAIN',
      '      <VST "VST: Sampler" sampler.dll 0 "" 1 ""',
      '        ${base64.encode(utf8.encode('hall.ir'))}',
      '        ${base64.encode(utf16le('verb.ir'))}',
      '      >',
      '    >',
    ].map((line) => '$line$eol').join();
    project.writeAsStringSync(
      project.readAsStringSync().replaceFirstMapped(
        RegExp('^  <TRACK .*\r?\n', multiLine: true),
        (m) => '${m[0]}$state',
      ),
    );
    const plugin = ['hall.ir', 'verb.ir'];
    for (final name in plugin) {
      File(h.path('$song/$name')).writeAsStringSync(name);
    }
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    final id = h.settings.libraries.single.id;
    final library = h.container.read(indexedLibrariesProvider)[id]!;
    final result = h.container.read(localIndexProvider).scanResult(id)!;
    final index = h.container.read(localIndexProvider);
    expect(index.issues(kind: ReportKind.otherFile), hasLength(4));

    await runFixes(tester, h, id, [
      for (final candidate in result.candidates)
        if (candidate.root == 'Artist/Album/Song')
          proposeFix(candidate, library, nodes: result.nodes),
    ]);
    expect(find.text('Moved to Assets · 2'), findsOne);
    // The files named by a plugin are reported, not moved.
    expect(find.text('Named by a plugin · 2'), findsOne);
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');

    for (final name in ['score.pdf', 'lyrics.txt']) {
      expect(File(h.path('$song/Assets/$name')).existsSync(), isTrue);
    }
    expect(File(h.path('$song/score.pdf')).existsSync(), isFalse);
    // The empty folder left behind stays; only the files named by a plugin
    // are left to sort.
    expect(Directory(h.path('$song/Versions/v1/notes')).existsSync(), isTrue);
    expect(
      index.issues(kind: ReportKind.otherFile).map((i) => i.item.path),
      unorderedEquals(plugin.map((name) => 'Artist/Album/Song/$name')),
    );
    for (final name in plugin) {
      expect(File(h.path('$song/$name')).existsSync(), isTrue, reason: name);
      expect(File(h.path('$song/Assets/$name')).existsSync(), isFalse);
    }

    // The trash emptied: the files named by a plugin are still in place.
    File(h.path('$song/.trash/old.txt'))
      ..createSync(recursive: true)
      ..writeAsStringSync('old');
    final card = find.widgetWithText(TitleCard, 'Song');
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: card, matching: find.byTooltip('Open detail')),
    );
    await tester.pumpAndSettle();
    await tapText(tester, 'TRASH');
    await waitForText(tester, 'old.txt');
    await tapText(tester, 'Empty the trash');
    expect(find.text('Delete 1 item permanently?'), findsOne);
    await tapText(tester, 'Empty the trash');
    await waitForText(tester, 'The trash is empty.');
    expect(File(h.path('$song/.trash/old.txt')).existsSync(), isFalse);
    for (final name in plugin) {
      expect(File(h.path('$song/$name')).existsSync(), isTrue, reason: name);
    }
  });

  testWidgets('organizing a title sets its render folder and moves its '
      'backups: it leaves To sort (#263)', (tester) async {
    const song = 'Band/Artist/Album/Song';
    // A project in the title folder, rendering into its folder, with its
    // REAPER backups beside it and in their own subfolder.
    h.copyFixture('empty.rpp', '$song/song.rpp');
    for (final path in [
      '$song/song.rpp-bak',
      '$song/song-2024-01-02_1230.rpp-bak',
      '$song/auto-save/song-2024-01-02_123045.rpp-bak',
    ]) {
      File(h.path(path))
        ..createSync(recursive: true)
        ..writeAsStringSync(path);
    }
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    final id = h.settings.libraries.single.id;
    final library = h.container.read(indexedLibrariesProvider)[id]!;
    final result = h.container.read(localIndexProvider).scanResult(id)!;
    final index = h.container.read(localIndexProvider);

    await runFixes(tester, h, id, [
      for (final candidate in result.candidates)
        if (candidate.root == 'Artist/Album/Song')
          proposeFix(candidate, library, nodes: result.nodes),
    ]);
    final counts = await reportCounts(tester);
    expect(counts['REAPER backups moved with their project'], 3);
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');

    for (final path in [
      '$song/Versions/song/song.rpp',
      '$song/Versions/song/song.rpp-bak',
      '$song/Versions/song/song-2024-01-02_1230.rpp-bak',
      '$song/Versions/song/auto-save/song-2024-01-02_123045.rpp-bak',
    ]) {
      expect(File(h.path(path)).existsSync(), isTrue, reason: path);
    }
    expect(Directory(h.path('$song/auto-save')).existsSync(), isFalse);
    expect(
      File(h.path('$song/Versions/song/song.rpp')).readAsStringSync(),
      contains(RegExp(r'RENDER_FILE "?Renders"?')),
    );
    // Rescanned: nothing is left to sort.
    expect(index.issues(kind: ReportKind.renderFileForm), isEmpty);
    expect(h.container.read(toSortCountProvider), 0);
  });

  testWidgets('organizing a title cleans its leftovers into Unsorted, its '
      'undo gives the tree back (#304)', (tester) async {
    const song = 'Band/Artist/Album/Song';
    // A project deep in a member folder, a peak file and an unreferenced
    // take beside it, an empty folder, a peak file at the root.
    h.copyCleanProject('$song/Drafting/Goyo/v1/x.rpp');
    for (final path in [
      '$song/Drafting/Goyo/v1/x.rpp.reapeaks',
      '$song/Drafting/Goyo/v1/old take.wav',
      '$song/song.reapeaks',
    ]) {
      File(h.path(path))
        ..createSync(recursive: true)
        ..writeAsStringSync(path);
    }
    Directory(h.path('$song/Empty')).createSync();
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    final id = h.settings.libraries.single.id;
    final library = h.container.read(indexedLibrariesProvider)[id]!;
    final result = h.container.read(localIndexProvider).scanResult(id)!;
    final dir = Directory(h.path(song));
    List<String> tree() => [
      for (final e in dir.listSync(recursive: true))
        p.relative(e.path, from: dir.path).replaceAll(r'\', '/'),
    ]..sort();
    final before = tree();

    // Listed in "To sort", its leftovers of now among its items.
    final candidate = result.candidates.single;
    expect(candidate.issues.items[ReportKind.leftover]?.map((i) => i.path), [
      'Artist/Album/Song/Empty',
      'Artist/Album/Song/song.reapeaks',
    ]);
    expect(h.container.read(toSortCountProvider), isNonZero);

    await runFixes(tester, h, id, [
      proposeFix(candidate, library, nodes: result.nodes),
    ]);
    final counts = await reportCounts(tester);
    expect(counts['Leftovers moved into the Unsorted folder of the title'], 2);
    expect(counts['Empty folders removed'], 1);
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');

    // Only its reserved folders and its node file are left.
    expect(
      [for (final e in dir.listSync()) p.relative(e.path, from: dir.path)]
        ..sort(),
      ['.node.json', 'Unsorted', 'Versions'],
    );
    for (final path in [
      'Unsorted/Drafting/Goyo/v1/x.rpp.reapeaks',
      'Unsorted/Drafting/Goyo/v1/old take.wav',
      'Unsorted/song.reapeaks',
      'Versions/x/x.rpp',
    ]) {
      expect(File(h.path('$song/$path')).existsSync(), isTrue, reason: path);
    }
    // Rescanned: it leaves "To sort".
    expect(h.container.read(toSortCountProvider), 0);

    // Undone: the tree as it was, files and folders, no file lost.
    final check = await tester.runAsync(() async {
      final storage = MountedFolderStorage(h.path('Band'));
      final migration = (await Migration.latest(storage))!;
      await undoFix(storage, migration, migration.journal.lastFix!);
      final read = (await Migration.latest(storage))!;
      return read.inventory.check(
        xxh3Hasher(storage),
        locate: read.journal.locate,
      );
    });
    expect(check!.isEmpty, isTrue, reason: '$check');
    expect(tree(), before);
  });

  testWidgets('the first inventory of an organization runs in the '
      'background, then a fix reuses it (#264)', (tester) async {
    final repository = h.path('Drive/Band');
    Directory(h.path('Work/Band')).createSync(recursive: true);
    h.copyFixture('render.rpp', 'Drive/Band/Artist/Album/Song/v1.rpp');
    await h.writeSettings();
    await h.start(tester);
    h.container.read(wizardActiveProvider.notifier).close();
    await tester.pumpAndSettle();
    final me = h.settings.identity.memberId;
    final organizing = h.catalog.organize(
      displayName: 'Band',
      repository: repository,
      workspace: h.path('Work/Band'),
      layout: Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
      members: [Member(me, 'Tester')],
      creator: me,
    );
    final entry = (await tester.runAsync(() => organizing))!;

    // A background task, not blocking the interface.
    final inventory = h.tasks.singleWhere(
      (t) =>
          t.label(lookupAppLocalizations(const Locale('en'))) ==
          'Inventory of “Band”',
    );
    expect(inventory.foreground, isFalse);
    await waitFor(
      tester,
      () => h.tasks.every((t) => t.isFinished),
      reason: 'scan and inventory done',
    );
    expect(
      h.tasks.firstWhere((t) => t.id == inventory.id).state,
      TaskState.done,
    );
    final storage = MountedFolderStorage(repository);
    Future<Migration> latest() async => (await tester.runAsync(
      () async => (await Migration.latest(storage))!,
    ))!;
    final first = await latest();
    expect(first.inventory.isComplete, isTrue);
    expect(first.journal.length, 0);

    // A fix of the repository: its own inventory, seeded by the first one.
    final id = entry.id;
    final library = h.container.read(indexedLibrariesProvider)[id]!;
    final result = h.container
        .read(localIndexProvider)
        .scanResult(id, source: RootKind.repository)!;
    final fixes = [
      for (final candidate in result.candidates)
        if (candidate.root == 'Artist/Album/Song')
          proposeFix(candidate, library, nodes: result.nodes),
    ];
    final before = h.tasks.length;
    unawaited(h.migration.fix(id, fixes, source: RootKind.repository));
    await waitFor(
      tester,
      () => h.tasks.length > before && h.tasks[before].isFinished,
      reason: 'batch done',
    );
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');
    final second = await latest();
    expect(second.folder, isNot(first.folder));
    expect(second.inventory.isComplete, isTrue);
    expect(second.journal.length, isNonZero);
  });

  testWidgets('at launch, the startup scan runs once the window is shown and '
      'an interrupted fix is offered (#298)', (tester) async {
    const take = 'Artist/Album/Song/Versions/v1/Alice/take.rpp';
    h.copyCleanProject('Band/Artist/Album/Song/Versions/v1/v1.rpp');
    h.copyCleanProject('Band/$take');
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    // The application stops during a lift, right after its move.
    await tester.runAsync(() async {
      final storage = MountedFolderStorage(h.path('Band'));
      final migration = Migration.start(storage);
      await migration.inventory.take(xxh3Hasher(storage));
      await migration.journal.startFix('organizeTitle', take);
      await migration.storage.move(
        take,
        'Artist/Album/Song/Versions/take/take.rpp',
      );
    });
    await h.restart(tester);
    expect(h.tasks, isEmpty);

    // `main()` starts the scan with the same call, on the window shown and
    // the first frame.
    final firstFrame = Completer<void>();
    final windowShown = Completer<void>();
    final started = startWhenShown(
      Future.wait([firstFrame.future, windowShown.future]),
      () => h.migration.startup(),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(h.tasks, isEmpty);
    expect(find.text('A fix was interrupted'), findsNothing);

    firstFrame.complete();
    windowShown.complete();
    await waitForText(tester, 'A fix was interrupted');
    await started;
    expect(h.tasks, isNotEmpty);
    expect(
      find.text(
        'The fix of $take in Band did not finish. Undo it to put its files '
        'back; no other fix can run on this library until then.',
      ),
      findsOne,
    );
  });

  testWidgets('organizing a title twice leaves its version folders '
      'unchanged (#297)', (tester) async {
    const song = 'Band/Artist/Album/Song';
    // Two versions with the same label.
    h.copyCleanProject('$song/a/v1.rpp');
    h.copyCleanProject('$song/b/v1.rpp');
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    final id = h.settings.libraries.single.id;
    final library = h.container.read(indexedLibrariesProvider)[id]!;
    Future<void> organize() async {
      final result = h.container.read(localIndexProvider).scanResult(id)!;
      await runFixes(tester, h, id, [
        for (final candidate in result.candidates)
          proposeFix(candidate, library, nodes: result.nodes),
      ]);
      expect(find.textContaining(lost), findsNothing);
      await tapText(tester, 'Close');
    }

    final versions = Directory(h.path('$song/Versions'));
    List<String> names() => [
      for (final e in versions.listSync())
        e.path.split(Platform.pathSeparator).last,
    ]..sort();
    List<String> tree() =>
        [for (final e in versions.listSync(recursive: true)) e.path]..sort();

    await organize();
    expect(names(), ['v1', 'v1 (2)']);
    final before = tree();

    // Nothing new to organize: nothing moves nor is renamed.
    await organize();
    expect(names(), ['v1', 'v1 (2)']);
    expect(tree(), before);
  });

  testWidgets('two versions with the same label and two owners are organized '
      'into <label> - <member> folders (#303)', (tester) async {
    const song = 'Band/Artist/Album/Song';
    // The owner of each is proposed from the name of its folder.
    h.copyCleanProject('$song/bebR/v1.rpp');
    h.copyCleanProject('$song/ferier/v1.rpp');
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    final id = h.settings.libraries.single.id;
    final library = h.container.read(indexedLibrariesProvider)[id]!.withMembers(
      const [
        Member(MemberId('bebr'), 'bebR'),
        Member(MemberId('ferier'), 'ferier'),
      ],
    );
    final result = h.container.read(localIndexProvider).scanResult(id)!;
    final fix = proposeFix(
      result.candidates.single,
      library,
      nodes: result.nodes,
    );
    expect(
      [for (final v in fix.versions) (v.folder, v.ownerName)],
      [('v1', 'bebR'), ('v1', 'ferier')],
    );

    await runFixes(tester, h, id, [fix]);
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');

    final names = [
      for (final e in Directory(h.path('$song/Versions')).listSync())
        e.path.split(Platform.pathSeparator).last,
    ]..sort();
    expect(names, ['v1', 'v1 - ferier']);
    for (final path in [
      '$song/Versions/v1/v1.rpp',
      '$song/Versions/v1 - ferier/v1.rpp',
    ]) {
      expect(File(h.path(path)).existsSync(), isTrue, reason: path);
    }
  });

  testWidgets('the preview of a title groups its operations by version, '
      'the report too (#302)', (tester) async {
    const song = 'Artist/Album/Song';
    // Two versions.
    h.copyCleanProject('Band/$song/a/v1.rpp');
    h.copyCleanProject('Band/$song/b/v1.rpp');
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    await tester.tap(find.textContaining('TO SORT //'));
    await tester.pumpAndSettle();
    final page = find.byType(ToSortPage);
    Finder inPage(Finder f) => find.descendant(of: page, matching: f);
    await showToSort(tester, inPage(find.text('Song')));
    await tester.tap(inPage(find.text('Song')));
    await tester.pumpAndSettle();
    await tapText(tester, 'Fix…');

    // One group per version, with its target folder, collapsed.
    Finder folder(String name) => find.byWidgetPredicate(
      (w) =>
          w is Text &&
          (w.data ?? '').startsWith('Folder: ') &&
          // Absolute in the report, with the separator of the system.
          (w.data ?? '').replaceAll(r'\', '/').endsWith('/Versions/$name'),
    );
    final plan = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(song),
    );
    await waitFor(
      tester,
      () => plan.evaluate().isNotEmpty,
      reason: 'preview computed',
    );
    await tester.tap(plan);
    await tester.pumpAndSettle();
    expect(folder('v1'), findsOne);
    expect(folder('v1 (2)'), findsOne);
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('v1')),
      findsNWidgets(2),
    );
    // The operations of a version stay hidden until it is opened.
    expect(
      find.descendant(of: dialog, matching: find.textContaining('Move ')),
      findsNothing,
    );

    // Fixed: the report is grouped the same way.
    final before = h.tasks.length;
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Fix 1 item'),
      ),
    );
    await waitFor(
      tester,
      () => h.tasks.length > before && !h.tasks[before].isRunning,
      reason: 'batch done',
    );
    expect(find.textContaining(lost), findsNothing);
    expect(folder('v1'), findsOne);
    expect(folder('v1 (2)'), findsOne);
    await tapText(tester, 'Close');
  });

  testWidgets('a fix shows its steps and their progress, then its report '
      '(#301)', (tester) async {
    const song = 'Artist/Album/Song';
    h.copyCleanProject('Band/$song/Versions/v1/v1.rpp');
    h.copyCleanProject('Band/$song/mixing/final.rpp');
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );
    final id = h.settings.libraries.single.id;
    final library = h.container.read(indexedLibrariesProvider)[id]!;
    final result = h.container.read(localIndexProvider).scanResult(id)!;
    final fix = proposeFix(
      result.candidates.singleWhere((c) => c.root == song),
      library,
      nodes: result.nodes,
    );

    // The preview reads the projects, then plans the media.
    final previewed = <String>[];
    final preview = h.migration.preview(
      id,
      [fix],
      onProgress: (p) => previewed.add(
        [p.step.name, if (p.done != null) '${p.done}/${p.known}'].join(' '),
      ),
    );
    await tester.runAsync(() async {
      await preview.plans;
      await preview.cancel();
    });
    expect(previewed.first, 'read');
    expect(previewed, contains('read 2/2'));
    expect(previewed.last, 'plan');

    // Each step of the batch, with the detail of its counts as it goes.
    final en = lookupAppLocalizations(const Locale('en'));
    final seen = <String>[];
    final listening = h.container.listen<List<BackgroundTask>>(tasksProvider, (
      _,
      tasks,
    ) {
      final task = tasks.lastOrNull;
      if (task == null || !task.isRunning) return;
      final line = [?task.step?.call(en), ?task.detail?.call(en)].join(' | ');
      if (seen.lastOrNull != line) seen.add(line);
    });
    addTearDown(listening.close);

    await runFixes(tester, h, id, [fix]);

    final complete = RegExp(r'^(\d+) / \1 ');
    String lastOf(String step) =>
        seen.lastWhere((l) => l.startsWith('$step | '));
    expect(
      [
        for (final line in seen)
          if (!line.contains(' | ')) line,
      ],
      containsAllInOrder([
        'Inventory of the files',
        'Fix 1 of 1: $song',
        'Checking that no file is lost',
        'Updating the library',
      ]),
    );
    for (final (step, unit) in [
      ('Inventory of the files', 'files'),
      ('Fix 1 of 1: $song', 'operations'),
      ('Checking that no file is lost', 'files'),
    ]) {
      final detail = lastOf(step).split(' | ').last;
      expect(detail, matches(complete), reason: step);
      expect(detail, endsWith(' $unit'), reason: step);
    }
    // Then the report opens, under the label of the task.
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text(en.taskFix(1)),
      ),
      findsOne,
    );
    expect(find.textContaining(lost), findsNothing);
    await tapText(tester, 'Close');
  });
}
