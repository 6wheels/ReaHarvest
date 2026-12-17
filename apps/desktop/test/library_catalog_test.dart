import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/state/library_catalog.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/ui/common/labels.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_env.dart';

/// Settings whose save fails.
class _FailingSettings extends SettingsNotifier {
  @override
  Future<void> persist(AppSettings settings) async =>
      throw const FileSystemException('disk full');
}

void main() {
  setUpLibraryEnv();

  test('creates a local library, then scans it into the index', () async {
    final band = folder('Band');
    final song = Directory(p.join(band, 'Artist', 'Album', 'Song'))
      ..createSync(recursive: true);
    File('../../test/fixtures/tracks.rpp')
        .copySync(p.join(song.path, 'v1.rpp'));
    final revision = container.read(indexRevisionProvider);

    await catalog.addLocal(
      folder: band,
      displayName: ' ',
      layout: Layout.classic(),
    );

    final entry = container.read(settingsProvider).libraries.single;
    expect(entry.displayName, 'Band');
    expect(entry.workspaceRoot, band);
    final library = (await readLibrary(MountedFolderStorage(band)))!;
    expect(library.id, entry.id);
    expect(library.mode, LibraryMode.local);
    expect(library.layout!.levels.map((l) => l.key), [
      'artist',
      'album',
      'title',
    ]);
    expect(index.titles().single.levels['title'], 'Song');
    // Frozen as soon as a title exists (SPEC §3.1).
    expect(await catalog.hasProjects(band), isTrue);
    expect(container.read(indexRevisionProvider), greaterThan(revision));
  });

  group('organizes a collaboration folder', () {
    late String repository;
    late String workspace;
    late MemberId me;

    setUp(() {
      repository = folder('Drive');
      workspace = folder('Work');
      me = container.read(settingsProvider).identity.memberId;
      final song = Directory(p.join(repository, 'Artist', 'Album', 'Song'))
        ..createSync(recursive: true);
      File('../../test/fixtures/tracks.rpp')
          .copySync(p.join(song.path, 'v1.rpp'));
    });

    /// Waits for the scan task started by the organization.
    Future<void> waitForTasks() async {
      final end = DateTime.now().add(const Duration(seconds: 30));
      while (DateTime.now().isBefore(end)) {
        final tasks = container.read(tasksProvider);
        if (tasks.isNotEmpty && tasks.every((t) => t.isFinished)) return;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      fail('The scan did not end');
    }

    Future<LibraryEntry> organize({List<Member>? members}) => catalog.organize(
      displayName: ' Band ',
      repository: repository,
      workspace: workspace,
      layout: Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
      members: members ?? [Member(me, 'Alice')],
      creator: me,
    );

    test('writes the client folder and the library, then scans', () async {
      final entry = await organize();

      final settings = container.read(settingsProvider);
      expect(settings.libraries.single.id, entry.id);
      expect(entry.displayName, 'Band');
      expect(entry.repositoryRoot, repository);
      expect(entry.workspaceRoot, workspace);
      final clientId = settings.clientId!;
      expect(isUlid(clientId), isTrue);

      final library = (await readLibrary(MountedFolderStorage(repository)))!;
      expect(library.id, entry.id);
      expect(library.mode, LibraryMode.collab);
      expect(library.collab!.createdBy, me);
      expect(library.collab!.ready, isFalse);
      expect(library.collab!.store, CollabStoreKind.journal);
      expect(isUlid(library.collab!.groupId), isTrue);
      expect(library.members, [Member(me, 'Alice')]);
      expect(library.knownValues.paths, [
        ['Artist'],
        ['Artist', 'Album'],
      ]);
      final client = File(
        p.join(repository, '.collab', me, clientId, 'client.json'),
      );
      expect(client.existsSync(), isTrue);
      expect(client.readAsStringSync(), contains('computerName'));
      // Nothing is written in the workspace.
      expect(Directory(workspace).listSync(), isEmpty);

      // The full scan runs as a task: the titles of the repository.
      await waitForTasks();
      final scan = index.scanResult(entry.id, source: RootKind.repository)!;
      expect(scan.candidates.single.root, 'Artist/Album/Song');
    });

    group('finishes the organization', () {
      late LibraryEntry entry;
      late MountedFolderStorage storage;

      setUp(() async {
        entry = await organize();
        await waitForTasks();
        storage = MountedFolderStorage(repository);
      });

      Future<FinishRefused> refused() async {
        try {
          await catalog.finish(entry.id);
        } on FinishRefused catch (e) {
          // Nothing is written.
          expect((await readLibrary(storage))!.collab!.ready, isFalse);
          return e;
        }
        fail('The end should be refused');
      }

      test('writes ready, keeping the other fields', () async {
        final before = (await readLibrary(storage))!;
        await catalog.finish(entry.id);

        final after = (await readLibrary(storage))!;
        expect(after.collab!.ready, isTrue);
        expect(after.collab!.createdBy, me);
        expect(after.collab!.groupId, before.collab!.groupId);
        expect(after.members, before.members);
        expect(after.knownValues.paths, before.knownValues.paths);
        expect(container.read(preparingLibrariesProvider), isEmpty);
      });

      test('after a migration whose inventory holds', () async {
        final migration = Migration.start(storage);
        await migration.inventory.take(xxh3Hasher(storage));
        await catalog.finish(entry.id);
        expect((await readLibrary(storage))!.collab!.ready, isTrue);
      });

      test('is refused to a member who is not the creator', () async {
        final library = (await readLibrary(storage))!;
        await writeLibrary(
          storage,
          Library(
            id: library.id,
            mode: library.mode,
            layout: library.layout,
            collab: CollabSettings(
              groupId: library.collab!.groupId,
              createdBy: const MemberId('someone-else'),
            ),
          ),
        );
        expect((await refused()).problem, FinishProblem.notCreator);
      });

      test('is refused while a fix is left to undo', () async {
        final migration = Migration.start(storage);
        await migration.inventory.take(xxh3Hasher(storage));
        await migration.journal.startFix('organizeTitle', 'Artist');
        expect((await refused()).problem, FinishProblem.fixToUndo);
      });

      test('is refused when the inventory shows a gap', () async {
        final migration = Migration.start(storage);
        await migration.inventory.take(xxh3Hasher(storage));
        File(p.join(repository, 'Artist/Album/Song/v1.rpp')).deleteSync();
        final e = await refused();
        expect(e.problem, FinishProblem.inventoryGap);
        expect(
          e.report.items[ReportKind.fileLost]!.single.path,
          endsWith('v1.rpp'),
        );
      });

      /// Writes an incomplete inventory, later than the one taken in the
      /// background.
      String incompleteInventory() {
        final folder = '$migrationFolderName/2099-01-01_000000_000';
        Directory(p.join(repository, folder)).createSync(recursive: true);
        File(p.join(repository, folder, Inventory.fileName)).writeAsStringSync(
          '{"path":"a.rpp","size":1,"modified":1,"hash":"00"}\n',
        );
        return folder;
      }

      test(
        'completes an incomplete inventory first (SPEC §5.8 step 2)',
        () async {
          final folder = incompleteInventory();

          await catalog.finish(entry.id);

          expect((await readLibrary(storage))!.collab!.ready, isTrue);
          final inventory = (await Inventory.read(storage, folder))!;
          expect(inventory.isComplete, isTrue);
          expect(inventory.files.keys, contains('Artist/Album/Song/v1.rpp'));
        },
      );

      test('is refused when the inventory is not completed', () async {
        incompleteInventory();
        // Cancelled as soon as it runs: the inventory is not completed.
        final sub = container.listen(tasksProvider, (_, tasks) {
          for (final t in tasks) {
            if (t.foreground && t.isRunning && !t.cancelling) {
              scheduleMicrotask(
                () => container.read(tasksProvider.notifier).cancel(t.id),
              );
            }
          }
        });
        addTearDown(sub.close);

        expect((await refused()).problem, FinishProblem.inventoryIncomplete);
      });
    });

    test('keeps the client id of the installation', () async {
      await container
          .read(settingsProvider.notifier)
          .change((s) => s.copyWith(clientId: '01HZZZZZZZZZZZZZZZZZZZZZZZ'));
      await organize();
      expect(
        container.read(settingsProvider).clientId,
        '01HZZZZZZZZZZZZZZZZZZZZZZZ',
      );
      expect(
        File(
          p.join(
            repository,
            '.collab',
            me,
            '01HZZZZZZZZZZZZZZZZZZZZZZZ',
            'client.json',
          ),
        ).existsSync(),
        isTrue,
      );
      await waitForTasks();
    });

    test('refuses the folders, writing nothing', () async {
      expect(
        await catalog.checkOrganizeFolders(repository, repository),
        OrganizeProblem.sameFolder,
      );
      expect(
        await catalog.checkOrganizeFolders(
          repository,
          p.join(repository, 'Artist'),
        ),
        OrganizeProblem.nested,
      );
      expect(await catalog.checkOrganizeFolders(workspace, repository), isNull);
      expect(await catalog.checkOrganizeFolders(repository, null), isNull);

      File(p.join(repository, libraryFileName)).writeAsStringSync('{');
      expect(
        await catalog.checkOrganizeFolders(repository, workspace),
        OrganizeProblem.invalidFile,
      );
      File(p.join(repository, libraryFileName)).deleteSync();

      await writeLibrary(
        MountedFolderStorage(repository),
        Library(
          id: LibraryId.generate(),
          mode: LibraryMode.local,
          layout: Layout.classic(),
        ),
      );
      await expectLater(
        organize(),
        throwsA(
          isA<OrganizeException>().having(
            (e) => e.problem,
            'problem',
            OrganizeProblem.alreadyLibrary,
          ),
        ),
      );
      expect(Directory(p.join(repository, '.collab')).existsSync(), isFalse);
      expect(container.read(settingsProvider).libraries, isEmpty);
    });

    test('refuses a folder of another library', () async {
      await catalog.addLocal(
        folder: workspace,
        displayName: 'Mine',
        layout: Layout.classic(),
      );
      expect(
        await catalog.checkOrganizeFolders(repository, workspace),
        OrganizeProblem.overlap,
      );
    });

    test(
      'a failure while adding the library is an organization failure',
      () async {
        final failing = ProviderContainer(
          overrides: [
            initialSettingsProvider.overrideWithValue(
              AppSettings(identity: LocalIdentity(me, 'Alice')),
            ),
            settingsProvider.overrideWith(_FailingSettings.new),
          ],
        );
        addTearDown(failing.dispose);
        try {
          await failing
              .read(libraryCatalogProvider)
              .organize(
                displayName: 'Band',
                repository: repository,
                workspace: workspace,
                layout: Layout.classic(),
                knownValues: const [],
                members: [Member(me, 'Alice')],
                creator: me,
              );
          fail('The organization should fail');
        } on OrganizeFailure catch (e) {
          // Both files were written: the message lists them.
          expect(e.written, hasLength(2));
          expect(e.written.last, p.join(repository, libraryFileName));
        }
      },
    );

    test('a failed write adds no library and lists what was written', () async {
      // The client folder cannot be created: a file takes its place.
      File(p.join(repository, '.collab')).writeAsStringSync('x');
      try {
        await organize();
        fail('The organization should fail');
      } on OrganizeFailure catch (e) {
        expect(e.written, isEmpty);
      }
      expect(container.read(settingsProvider).libraries, isEmpty);
      expect(container.read(settingsProvider).clientId, isNull);
      expect(File(p.join(repository, libraryFileName)).existsSync(), isFalse);
    });
  });

  test('a free tree feeds the filters and labels', () async {
    final songs = folder('Songs');
    final demo = Directory(p.join(songs, 'Demo'))..createSync();
    File('../../test/fixtures/tracks.rpp')
      ..copySync(p.join(songs, 'root.rpp'))
      ..copySync(p.join(demo.path, 'v1.rpp'));

    await catalog.addLocal(
      folder: songs,
      displayName: 'My songs',
      layout: null,
    );

    final options = container.read(filterOptionsProvider);
    expect(options.levels, isEmpty);
    final title = container.read(titlesProvider).single;
    // The root holds a project: one title, named after the library.
    expect(title.levels, {'title': 'My songs'});
    expect(titleName(title), 'My songs');
    expect(parentLevels(title), isEmpty);
    expect(parentLevels(index.titles().single), isEmpty);
  });

  test('a free tree root title keeps its root (#181)', () async {
    final library = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: null,
    );
    await container
        .read(settingsProvider.notifier)
        .change(
          (s) => s.addLibrary(
            LibraryEntry(
              id: library.id,
              displayName: 'Songs',
              workspaceRoot: folder('Songs'),
            ),
          ),
        );
    final writer = LocalIndex.open(container.read(indexPathProvider));
    writer.update(
      library,
      ScanResult(
        titles: [
          Title(
            id: NodeId.generate(),
            libraryId: library.id,
            path: '',
            levels: const {},
            source: RootKind.repository,
          ),
        ],
        freeTree: true,
      ),
      source: RootKind.repository,
    );
    writer.close();
    container.read(indexRevisionProvider.notifier).bump();

    final title = container.read(titlesProvider).single;
    expect(title.levels, {'title': 'Songs'});
    expect(title.source, RootKind.repository);
  });

  test('the roots of a collab library: known values used in any root, '
      'nothing to adopt in the repository (#181)', () async {
    final repository = folder('Repository');
    final workspace = folder('Workspace');
    final library = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.collab,
      layout: Layout.classic(),
      collab: CollabSettings(groupId: GroupId.generate()),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
        KnownValue('Band', [KnownValue('Album')]),
      ],
    );
    final storage = MountedFolderStorage(repository);
    await writeLibrary(storage, library);
    // A title in each root, its version not adopted.
    for (final (r, artist) in [(repository, 'Artist'), (workspace, 'Band')]) {
      final version = p.join(r, artist, 'Album', 'Song', 'Versions', 'v1');
      Directory(version).createSync(recursive: true);
      File(p.join(version, 'v1.rpp')).writeAsStringSync(
        '<REAPER_PROJECT 0.1 "7.0" 0\n  RECORD_PATH "Media" ""\n>\n',
      );
    }
    for (final (dir, level) in [
      ('Artist', 'artist'),
      ('Artist/Album', 'album'),
      ('Artist/Album/Song', 'title'),
    ]) {
      await writeNodeFile(storage, dir, NodeFile(NodeId.generate(), level));
    }
    final entry = LibraryEntry(
      id: library.id,
      displayName: 'Collab',
      workspaceRoot: workspace,
      repositoryRoot: repository,
    );
    await container
        .read(settingsProvider.notifier)
        .change((s) => s.addLibrary(entry));
    await scans.scanAll();

    expect([
      for (final t in container.read(titlesProvider)) t.source,
    ], unorderedEquals([RootKind.repository, RootKind.workspace]));
    expect(
      [for (final (t, _) in container.read(toAdoptProvider)) t.source],
      [RootKind.workspace],
    );
    final known = await catalog.knownValuesOf(entry);
    expect(known.used, {'Artist', 'Artist/Album', 'Band', 'Band/Album'});
  });

  test('attaches the library already described in the folder', () async {
    final solo = folder('Solo');
    final library = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: null,
    );
    await writeLibrary(MountedFolderStorage(solo), library);
    expect((await catalog.existing(solo))!.id, library.id);

    await catalog.addLocal(
      folder: solo,
      displayName: 'Solo work',
      layout: null,
    );

    final entry = container.read(settingsProvider).libraries.single;
    expect((entry.id, entry.displayName), (library.id, 'Solo work'));
    expect((await readLibrary(MountedFolderStorage(solo)))!.isFreeTree, isTrue);
  });

  test('a removal waits for the scan running on the library', () async {
    await bandWithSong();
    final entry = container.read(settingsProvider).libraries.single;
    final hold = Completer<void>();
    final scanning = container.read(libraryTurnsProvider).run(
      entry.id,
      () async {
        await hold.future;
        await scans.scan(entry);
      },
    );
    final removing = catalog.remove(entry.id);
    hold.complete();
    await Future.wait([scanning, removing]);
    expect(index.libraries(), isEmpty);
    expect(index.titles(), isEmpty);
  });

  test('re-adding a removed library can change its layout', () async {
    final band = folder('Band');
    await catalog.addLocal(
      folder: band,
      displayName: '',
      layout: Layout.classic(),
    );
    final id = container.read(settingsProvider).libraries.single.id;
    await catalog.remove(id);

    await catalog.addLocal(
      folder: band,
      displayName: '',
      layout: Layout.film(),
    );

    final read = (await readLibrary(MountedFolderStorage(band)))!;
    expect(read.id, id);
    expect(read.layout!.leaf.key, 'scene');
    expect(container.read(settingsProvider).libraries.single.id, id);
  });

  test('a library holding titles keeps its layout', () async {
    final band = folder('Band');
    final song = Directory(p.join(band, 'Artist', 'Album', 'Song'))
      ..createSync(recursive: true);
    File('../../test/fixtures/tracks.rpp')
        .copySync(p.join(song.path, 'v1.rpp'));
    await catalog.addLocal(
      folder: band,
      displayName: '',
      layout: Layout.classic(),
    );
    final id = container.read(settingsProvider).libraries.single.id;
    await catalog.remove(id);
    expect(await catalog.existing(band), isNotNull);
    expect(await catalog.hasProjects(band), isTrue);

    await expectLater(
      catalog.addLocal(folder: band, displayName: '', layout: Layout.film()),
      throwsA(
        isA<LibraryException>().having(
          (e) => e.problem,
          'problem',
          LibraryProblem.layoutLocked,
        ),
      ),
    );
    expect(container.read(settingsProvider).libraries, isEmpty);

    await catalog.addLocal(
      folder: band,
      displayName: '',
      layout: Layout.classic(),
    );
    expect(container.read(settingsProvider).libraries.single.id, id);
  });

  test('a free tree holding projects is locked too', () async {
    final solo = folder('Solo');
    final library = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: null,
    );
    await writeLibrary(MountedFolderStorage(solo), library);
    Directory(p.join(solo, 'Backups')).createSync();
    File(p.join(solo, 'Backups', 'old.rpp')).writeAsStringSync('');
    expect(await catalog.hasProjects(solo), isFalse);

    File(p.join(solo, 'Demo.RPP')).writeAsStringSync('');
    expect(await catalog.hasProjects(solo), isTrue);
  });

  test('rejects cloud libraries, overlaps and invalid files', () async {
    final shared = folder('Shared');
    await writeLibrary(
      MountedFolderStorage(shared),
      Library(
        id: LibraryId.generate(),
        mode: LibraryMode.cloud,
        layout: Layout.classic(),
      ),
    );
    final broken = folder('Broken');
    File(p.join(broken, libraryFileName)).writeAsStringSync('{"mode": 1}');
    final band = folder('Band');
    await catalog.addLocal(folder: band, displayName: '', layout: null);

    Future<LibraryProblem?> problem(String folder) async {
      try {
        await catalog.addLocal(folder: folder, displayName: '', layout: null);
        return null;
      } on LibraryException catch (e) {
        return e.problem;
      }
    }

    expect(await problem(shared), LibraryProblem.unsupportedMode);
    expect(await problem(broken), LibraryProblem.invalidFile);
    expect(await problem(folder('Band/Sub')), LibraryProblem.overlap);
    expect(File(p.join(band, 'Sub', libraryFileName)).existsSync(), isFalse);
    expect(container.read(settingsProvider).libraries, hasLength(1));
  });

  test('removal forgets the library and keeps its files', () async {
    final band = folder('Band');
    await catalog.addLocal(folder: band, displayName: '', layout: null);
    final id = container.read(settingsProvider).libraries.single.id;

    final navigation = container.read(navigationProvider.notifier);
    navigation.setFilter(TitleFilter(libraries: {id}));
    navigation.saveView('Band only');

    await catalog.remove(id);

    expect(container.read(settingsProvider).libraries, isEmpty);
    final filtered = container.read(navigationProvider);
    expect(filtered.filter.libraries, isEmpty);
    expect(filtered.savedViews.single.filter.libraries, isEmpty);
    expect(index.libraries(), isEmpty);
    expect(File(p.join(band, libraryFileName)).existsSync(), isTrue);
  });

  test('declares members and adopts for one of them', () async {
    await bandWithSong();
    final entry = container.read(settingsProvider).libraries.single;
    expect(await catalog.membersOf(entry), isEmpty);
    const bob = Member(MemberId('B'), 'Bob');
    await catalog.setMembers(entry, const [bob]);
    expect(await catalog.membersOf(entry), const [bob]);
    expect(container.read(indexedLibrariesProvider).values.single.members, [
      bob,
    ]);

    await versions.adopt(title(), version('v1.rpp'), '', owner: bob.id);
    expect(version('v1.rpp').metadata!.owner, bob.id);
  });

  test('declares, edits and extends the known values', () async {
    final band = folder('Declared');
    final song = p.join(band, 'Artist', 'Album', 'Song');
    Directory(song).createSync(recursive: true);
    File('../../test/fixtures/tracks.rpp').copySync(p.join(song, 'v1.rpp'));
    expect(await catalog.hasProjects(band), isTrue);
    final prefilled = await catalog.prefillKnownValues(band, Layout.classic());
    expect(prefilled, const [
      KnownValue('Artist', [KnownValue('Album')]),
    ]);

    await catalog.addLocal(
      folder: band,
      displayName: 'Declared',
      layout: Layout.classic(),
      knownValues: prefilled,
    );
    final storage = MountedFolderStorage(band);
    expect((await readLibrary(storage))!.knownValues, prefilled);
    final entry = container.read(settingsProvider).libraries.single;

    final values = const [
      KnownValue('Artist', [KnownValue('Album'), KnownValue('Live')]),
    ];
    await catalog.setKnownValues(entry, values, read: prefilled);
    expect((await readLibrary(storage))!.knownValues, values);
    expect(container.read(tasksProvider).last.openReport, isTrue);
    final known = await catalog.knownValuesOf(entry);
    expect(known.values, values);
    expect(known.used, {'Artist', 'Artist/Album'});

    // A title moved under a new artist adds it to the known values.
    File('../../test/fixtures/render-file.rpp')
        .copySync(p.join(band, 'loose.rpp'));
    await scans.scanAll();
    await migration.fix(entry.id, [
      MoveProject(
        const FixVersion('loose.rpp', folder: 'loose', label: 'loose'),
        'Solo/Demo/X',
        level: 'title',
      ),
    ]);
    expect((await readLibrary(storage))!.knownValues, [
      ...values,
      const KnownValue('Solo', [KnownValue('Demo')]),
    ]);
    // Already known: unchanged.
    File('../../test/fixtures/render-file.rpp')
        .copySync(p.join(band, 'other.rpp'));
    await scans.scanAll();
    await migration.fix(entry.id, [
      MoveProject(
        const FixVersion('other.rpp', folder: 'other', label: 'other'),
        'Solo/Demo/Y',
        level: 'title',
      ),
    ]);
    expect((await readLibrary(storage))!.knownValues, hasLength(2));

    // A library without known values keeps none, and one without
    // .library.json is left alone.
    await catalog.setKnownValues(
      LibraryEntry(
        id: LibraryId.generate(),
        displayName: 'None',
        workspaceRoot: folder('None'),
      ),
      values,
      read: const [],
    );
    expect(await readLibrary(MountedFolderStorage(folder('None'))), isNull);
  });

  test(
    'saving known values keeps those added since the editor opened',
    () async {
      final band = folder('Merge');
      Directory(band).createSync(recursive: true);
      const opened = [
        KnownValue('Artist', [KnownValue('Album'), KnownValue('Live')]),
      ];
      await catalog.addLocal(
        folder: band,
        displayName: 'Merge',
        layout: Layout.classic(),
        knownValues: opened,
      );
      final storage = MountedFolderStorage(band);
      final entry = container.read(settingsProvider).libraries.single;

      // A batch adds Artist/New while the editor is open.
      final library = (await readLibrary(storage))!;
      await writeLibrary(
        storage,
        library.withKnownValues(opened.withPath(['Artist', 'New'])),
      );

      // The user removes Live and saves.
      await catalog.setKnownValues(
        entry,
        opened.withoutPath(['Artist', 'Live']),
        read: opened,
      );
      expect((await readLibrary(storage))!.knownValues, const [
        KnownValue('Artist', [KnownValue('Album'), KnownValue('New')]),
      ]);
    },
  );
}
