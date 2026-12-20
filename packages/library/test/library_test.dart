import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:test/test.dart';

/// In-memory [RepositoryStorage] holding files only.
final class MemoryStorage implements RepositoryStorage {
  final files = <String, List<int>>{};

  @override
  Future<StorageEntry?> stat(String path) async {
    final data = files[path];
    if (data == null) {
      // A folder exists while it holds a file.
      if (!files.keys.any((f) => f.startsWith('$path/'))) return null;
      return StorageEntry(
        path: path,
        isDirectory: true,
        size: 0,
        modified: DateTime(2026),
      );
    }
    return StorageEntry(
      path: path,
      isDirectory: false,
      size: data.length,
      modified: DateTime(2026),
    );
  }

  @override
  Stream<List<int>> read(String path) => Stream.value(files[path]!);

  @override
  Future<void> write(String path, Stream<List<int>> content) async {
    files[path] = [await for (final chunk in content) ...chunk];
  }

  @override
  Future<List<StorageEntry>> list(String dir, {bool recursive = false}) =>
      throw UnimplementedError();

  @override
  Future<void> append(String path, List<int> bytes) async =>
      files[path] = [...?files[path], ...bytes];

  @override
  Future<void> move(String from, String to) => throw UnimplementedError();

  @override
  Future<void> createDirectory(String path) => throw UnimplementedError();

  @override
  Future<void> delete(String path) async => files.remove(path);

  @override
  Future<void> deleteEmptyDirectory(String path) => throw UnimplementedError();

  @override
  Future<void> setModified(String path, DateTime modified) async {}
}

void main() {
  group('.library.json', () {
    test('is absent from an empty root', () async {
      expect(await readLibrary(MemoryStorage()), isNull);
    });

    test('round-trips a collab library through storage', () async {
      final storage = MemoryStorage();
      final library = Library(
        id: LibraryId.generate(),
        mode: LibraryMode.collab,
        layout: LayoutTemplate.classic.create(),
        collab: CollabSettings(
          groupId: GroupId.generate(),
          store: CollabStoreKind.pocketbase,
          backendUrl: 'https://example.com',
        ),
      );
      await writeLibrary(storage, library);

      final json = jsonDecode(utf8.decode(storage.files[libraryFileName]!));
      expect(json['schemaVersion'], 1);
      expect(json['collab']['store'], 'pocketbase');

      final read = (await readLibrary(storage))!;
      expect(read.id, library.id);
      expect(read.mode, LibraryMode.collab);
      expect(read.layout!.levels.map((l) => l.key), [
        'artist',
        'album',
        'title',
      ]);
      expect(read.collab!.groupId, library.collab!.groupId);
      expect(read.collab!.backendUrl, 'https://example.com');
    });

    test('finishes the organization, keeping the other fields', () async {
      final storage = MemoryStorage();
      final library = Library(
        id: LibraryId.generate(),
        mode: LibraryMode.collab,
        layout: LayoutTemplate.classic.create(),
        collab: CollabSettings(
          groupId: GroupId.generate(),
          createdBy: const MemberId('M1'),
          backendUrl: 'https://example.com',
        ),
        members: const [Member(MemberId('M1'), 'Alice')],
      ).withKnownValues(const [KnownValue('Artist')]);
      await writeLibrary(storage, library);

      await finishOrganization(storage);

      final read = (await readLibrary(storage))!;
      expect(read.collab!.ready, isTrue);
      expect(read.collab!.createdBy, 'M1');
      expect(read.collab!.groupId, library.collab!.groupId);
      expect(read.collab!.backendUrl, 'https://example.com');
      expect(read.members, library.members);
      expect(read.knownValues, library.knownValues);
      expect(read.id, library.id);
    });

    test('cannot finish a library that is not collab', () async {
      final storage = MemoryStorage();
      await expectLater(finishOrganization(storage), throwsStateError);
      await writeLibrary(
        storage,
        Library(
          id: LibraryId.generate(),
          mode: LibraryMode.local,
          layout: null,
        ),
      );
      await expectLater(finishOrganization(storage), throwsStateError);
    });

    test('writes the client file of an installation', () async {
      final storage = MemoryStorage();
      final path = await writeClientFile(
        storage,
        memberId: const MemberId('M1'),
        clientId: 'C1',
        computerName: 'studio',
        date: DateTime.utc(2026, 11, 20, 10),
      );
      expect(path, '.collab/M1/C1/client.json');
      final json = jsonDecode(utf8.decode(storage.files[path]!));
      expect(json['computerName'], 'studio');
      expect(json['date'], '2026-11-20T10:00:00.000Z');
    });

    test('round-trips a custom layout and a free tree', () async {
      final storage = MemoryStorage();
      final custom = Layout(
        const [
          LayoutLevel('client'),
          LayoutLevel('spot', labels: {'en': 'Spot', 'fr': 'Annonce'}),
        ],
        renderMetadata: {'client': 'artist', 'spot': 'title'},
      );
      await writeLibrary(
        storage,
        Library(
          id: LibraryId.generate(),
          mode: LibraryMode.cloud,
          layout: custom,
        ),
      );
      final read = (await readLibrary(storage))!;
      expect(read.layout!.leaf.label('fr'), 'Annonce');
      expect(read.layout!.leaf.label('de'), 'Spot');
      expect(read.layout!.levels.first.label('fr'), 'client');
      expect(read.layout!.renderMetadata, {
        'client': 'artist',
        'spot': 'title',
      });

      await writeLibrary(
        storage,
        Library(
          id: LibraryId.generate(),
          mode: LibraryMode.local,
          layout: null,
        ),
      );
      expect((await readLibrary(storage))!.isFreeTree, isTrue);
    });

    test('provides the templates', () {
      expect(LayoutTemplate.projectOriented.create().levels.length, 2);
      expect(LayoutTemplate.film.create().leaf.key, 'scene');
    });

    test('adds the folders of existing paths to the known values', () async {
      final storage = MemoryStorage()
        ..files['Artist/New/One/one.rpp'] = [1]
        ..files['Artist/Album/Song/song.rpp'] = [1];
      final library =
          Library(
            id: LibraryId.generate(),
            mode: LibraryMode.local,
            layout: Layout.classic(),
          ).withKnownValues(const [
            KnownValue('Artist', [KnownValue('Album')]),
          ]);
      await writeLibrary(storage, library);

      final added = await addKnownPaths(storage, [
        'Artist/New/One',
        'Artist/Album/Song',
        'Artist/Gone/Two',
      ]);

      expect(added, ['Artist/New']);
      final known = (await readLibrary(storage))!.knownValues;
      expect(known.knows(['Artist', 'New']), isTrue);
      expect(known.knows(['Artist', 'Gone']), isFalse);
      expect(await addKnownPaths(storage, ['Artist/New/One']), isEmpty);
    });

    test('adds no known value to a library declaring none', () async {
      final storage = MemoryStorage()..files['Artist/New/One/one.rpp'] = [1];
      expect(await addKnownPaths(storage, ['Artist/New/One']), isEmpty);
      await writeLibrary(
        storage,
        Library(
          id: LibraryId.generate(),
          mode: LibraryMode.local,
          layout: Layout.classic(),
        ),
      );
      expect(await addKnownPaths(storage, ['Artist/New/One']), isEmpty);
      expect((await readLibrary(storage))!.knownValues, isEmpty);
    });
  });

  group('settings', () {
    test('a library entry tells the folder of each of its roots', () {
      const local = LibraryEntry(
        id: LibraryId('l'),
        displayName: 'Local',
        workspaceRoot: '/w',
      );
      const collab = LibraryEntry(
        id: LibraryId('c'),
        displayName: 'Collab',
        workspaceRoot: '/w',
        repositoryRoot: '/r',
      );
      expect(local.rootKinds, [RootKind.workspace]);
      expect(collab.rootKinds, [RootKind.workspace, RootKind.repository]);
      expect(collab.rootOf(RootKind.repository), '/r');
      expect(collab.rootOf(RootKind.workspace), '/w');
      expect(local.rootOf(RootKind.repository), '/w');
    });

    late Directory dir;
    late String path;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('reaharvest_settings');
      path = p.join(dir.path, 'nested', 'settings.json');
    });

    tearDown(() => dir.delete(recursive: true));

    test('creates a local identity on first launch, then keeps it', () async {
      final first = await SettingsFile(path).load();
      expect(isUlid(first.identity.memberId), isTrue);
      expect(first.identity.displayName, isNotEmpty);
      expect(first.libraries, isEmpty);
      expect(File(path).existsSync(), isTrue);

      final again = await SettingsFile(path).load();
      expect(again.identity.memberId, first.identity.memberId);
    });

    test('treats an empty file as a first launch', () async {
      File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync('');
      final settings = await SettingsFile(path).load();
      expect(isUlid(settings.identity.memberId), isTrue);
      expect(File(path).lengthSync(), greaterThan(0));
    });

    group('unusable file', () {
      Future<void> expectKept(String content, Matcher failure) async {
        File(path)
          ..createSync(recursive: true)
          ..writeAsStringSync(content);
        await expectLater(SettingsFile(path).load(), throwsA(failure));
        expect(File(path).readAsStringSync(), content);
      }

      test('truncated file', () async {
        await expectKept(
          '{"schemaVersion": 1, "identity": {',
          isA<SettingsUnreadableException>(),
        );
      });

      test('wrong shape', () async {
        await expectKept('[1, 2]', isA<SettingsUnreadableException>());
        await expectKept(
          '{"schemaVersion": 1, "libraries": 3}',
          isA<SettingsUnreadableException>(),
        );
      });

      test('missing or other schema version', () async {
        await expectKept('{}', isA<SettingsUnreadableException>());
        await expectKept(
          '{"schemaVersion": 0}',
          isA<SettingsUnreadableException>(),
        );
        await expectKept(
          '{"schemaVersion": "2"}',
          isA<SettingsUnreadableException>(),
        );
      });

      test('newer schema version', () async {
        await expectKept(
          '{"schemaVersion": ${AppSettings.schemaVersion + 1}}',
          isA<SettingsNewerException>(),
        );
      });

      test('set aside, then new settings on the next load', () async {
        File(path)
          ..createSync(recursive: true)
          ..writeAsStringSync('broken');
        final aside = await SettingsFile(path).setAside();
        expect(
          p.basename(aside),
          matches(RegExp(r'^settings\.json\.broken-\d{8}-\d{6}$')),
        );
        expect(File(aside).readAsStringSync(), 'broken');
        expect(File(path).existsSync(), isFalse);

        final settings = await SettingsFile(path).load();
        expect(settings.libraries, isEmpty);
      });
    });

    test('round-trips libraries and paths', () async {
      final file = SettingsFile(path);
      final settings = (await file.load())
          .copyWith(
            identity: const LocalIdentity(MemberId('M'), 'Alice'),
            reaperExecutable: '/opt/reaper/reaper',
            reaperResources: '/home/alice/.config/REAPER',
            templatesFolder: '/templates',
            theme: ThemePreference.dark,
            accent: AccentPreference.violet,
            textScale: 1.2,
            language: 'fr',
            showInTray: true,
            showTags: false,
            openAfterDuplicate: true,
            onProjectOpen: ProjectOpenAction.close,
            navigation: const NavigationSettings(
              displayMode: DisplayMode.tree,
              query: 'tide',
              filter: TitleFilter(
                levels: {
                  'artist': {'Band'},
                },
                libraries: {LibraryId('L1')},
                modes: {LibraryMode.local},
                statuses: {'mixing', 'done'},
                owners: {MemberId('M')},
                missingPlugins: true,
                toAdopt: true,
              ),
              savedViews: [
                SavedView(
                  name: 'Mixing',
                  filter: TitleFilter(statuses: {'mixing'}),
                ),
              ],
            ),
          )
          .addLibrary(
            const LibraryEntry(
              id: LibraryId('L1'),
              displayName: 'Band',
              workspaceRoot: '/work/band',
              repositoryRoot: '/drive/band',
              templatesFolder: '/work/band-templates',
            ),
          )
          .addLibrary(
            const LibraryEntry(
              id: LibraryId('L2'),
              displayName: 'Solo',
              workspaceRoot: '/work/solo',
            ),
          );
      await file.save(settings);

      final read = await file.load();
      expect(read.identity.displayName, 'Alice');
      expect(read.reaperExecutable, '/opt/reaper/reaper');
      expect(read.reaperResources, '/home/alice/.config/REAPER');
      expect(read.templatesFolder, '/templates');
      expect(
        (read.theme, read.accent, read.textScale, read.language),
        (ThemePreference.dark, AccentPreference.violet, 1.2, 'fr'),
      );
      expect(
        (read.showInTray, read.onProjectOpen),
        (true, ProjectOpenAction.close),
      );
      expect(read.showTags, isFalse);
      expect(read.openAfterDuplicate, isTrue);
      final fresh = AppSettings.fromJson({
        ...settings.toJson(),
        'showInTray': null,
        'showTags': null,
        'openAfterDuplicate': null,
        'onProjectOpen': 'unknown',
      });
      expect(
        (fresh.showInTray, fresh.onProjectOpen),
        (false, ProjectOpenAction.nothing),
      );
      expect(fresh.showTags, isTrue);
      expect(fresh.openAfterDuplicate, isFalse);
      final nav = read.navigation;
      expect((nav.displayMode, nav.query), (DisplayMode.tree, 'tide'));
      expect(nav.filter.toJson(), settings.navigation.filter.toJson());
      expect(nav.filter.isEmpty, isFalse);
      expect(nav.savedViews.single.name, 'Mixing');
      expect(nav.savedViews.single.filter.statuses, {'mixing'});
      expect(nav.filter.withLevel('artist', const {}).levels, isEmpty);
      expect(const TitleFilter().isEmpty, isTrue);
      // Saved before the level values were renamed from tags.
      final legacy = TitleFilter.fromJson({
        'tags': {
          'artist': ['A'],
        },
      });
      expect(legacy.levels, {
        'artist': {'A'},
      });
      // A list under 'tags' is not a level filter.
      expect(
        TitleFilter.fromJson({
          'tags': ['live'],
        }).levels,
        isEmpty,
      );
      expect(read.libraries.map((l) => l.id), ['L1', 'L2']);
      expect(read.libraries[0].libraryRoot, '/drive/band');
      expect(read.libraries[0].templatesFolder, '/work/band-templates');
      expect(read.libraries[1].libraryRoot, '/work/solo');
      expect(read.libraries[1].repositoryRoot, isNull);

      expect(
        read.removeLibrary(const LibraryId('L1')).libraries.single.id,
        'L2',
      );

      final kept = read.copyWith(theme: ThemePreference.light);
      expect(kept.reaperExecutable, '/opt/reaper/reaper');
      final reset = read.copyWith(
        reaperExecutable: null,
        templatesFolder: null,
      );
      expect(reset.reaperExecutable, isNull);
      expect(reset.templatesFolder, isNull);
      expect(reset.reaperResources, '/home/alice/.config/REAPER');
    });

    test('clamps a stored text scale to the supported range', () {
      double scaleOf(Object? value) => AppSettings.fromJson({
        'schemaVersion': 1,
        'identity': {'memberId': 'M', 'displayName': 'Alice'},
        'libraries': <Object?>[],
        'textScale': value,
      }).textScale;

      expect(scaleOf(0.5), 0.75);
      expect(scaleOf(2), 1.5);
      expect(scaleOf(1.1), 1.1);
      expect(scaleOf(null), 1.0);
    });

    test('rejects an unsupported schema', () {
      expect(
        () => AppSettings.fromJson({'schemaVersion': 2}),
        throwsFormatException,
      );
    });

    test(
      'the client id of the installation round-trips, absent by default',
      () {
        final settings = AppSettings(
          identity: const LocalIdentity(MemberId('M'), 'Alice'),
        );
        expect(settings.clientId, isNull);
        expect(settings.toJson().containsKey('clientId'), isFalse);
        final set = settings.copyWith(clientId: '01HZZZZZZZZZZZZZZZZZZZZZZZ');
        expect(set.copyWith(showTags: false).clientId, set.clientId);
        expect(AppSettings.fromJson(set.toJson()).clientId, set.clientId);
      },
    );

    test('overlapping tells the library having a folder in common', () {
      final settings =
          AppSettings(identity: const LocalIdentity(MemberId('M'), 'Alice'))
              .addLibrary(
                LibraryEntry(
                  id: const LibraryId('L1'),
                  displayName: 'Band',
                  workspaceRoot: p.join('work', 'band'),
                ),
              );
      expect(
        settings.overlapping([p.join('work', 'band', 'x')])?.id,
        const LibraryId('L1'),
      );
      expect(settings.overlapping([p.join('other')]), isNull);
    });

    test('a folder belongs to one library only', () {
      final settings =
          AppSettings(identity: const LocalIdentity(MemberId('M'), 'Alice'))
              .addLibrary(
                LibraryEntry(
                  id: const LibraryId('L1'),
                  displayName: 'Band',
                  workspaceRoot: p.join('work', 'band'),
                  repositoryRoot: p.join('drive', 'band'),
                ),
              );
      LibraryEntry entry(String workspace, [String? repository]) =>
          LibraryEntry(
            id: const LibraryId('L2'),
            displayName: 'Other',
            workspaceRoot: workspace,
            repositoryRoot: repository,
          );

      for (final bad in [
        entry(p.join('work', 'band')),
        entry(p.join('work', 'band', 'sub')),
        entry('work'),
        entry(p.join('work', 'other'), p.join('drive', 'band', 'x')),
      ]) {
        expect(() => settings.addLibrary(bad), throwsArgumentError);
      }
      expect(
        () => settings.addLibrary(
          LibraryEntry(
            id: const LibraryId('L1'),
            displayName: 'Dup',
            workspaceRoot: p.join('elsewhere'),
          ),
        ),
        throwsArgumentError,
      );
      expect(
        settings
            .addLibrary(entry(p.join('work', 'band2'), p.join('drive', 'b2')))
            .libraries
            .length,
        2,
      );
    });
  });

  test('removing a library drops it from the filter and saved views', () {
    const kept = LibraryId('L1');
    const removed = LibraryId('L2');
    const filter = TitleFilter(libraries: {kept, removed}, statuses: {'idea'});
    final settings = AppSettings(
      identity: const LocalIdentity(MemberId('M'), 'Alice'),
      libraries: const [
        LibraryEntry(id: kept, displayName: 'A', workspaceRoot: '/a'),
        LibraryEntry(id: removed, displayName: 'B', workspaceRoot: '/b'),
      ],
      navigation: const NavigationSettings(
        query: 'tide',
        filter: filter,
        savedViews: [SavedView(name: 'Mine', query: 'q', filter: filter)],
      ),
    ).removeLibrary(removed);

    final navigation = settings.navigation;
    expect(navigation.query, 'tide');
    expect(navigation.filter.libraries, {kept});
    expect(navigation.filter.statuses, {'idea'});
    final view = navigation.savedViews.single;
    expect((view.name, view.query), ('Mine', 'q'));
    expect(view.filter.libraries, {kept});
  });
}
