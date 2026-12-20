import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:reaharvest_repository/src/windows_hidden.dart' as windows;
import 'package:reaharvest_rpp/reaharvest_rpp.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

const fixtures = '../../test/fixtures';

/// Issues about the media, record path and render target of the projects
/// (SPEC §4.3): left out of the layout tests, the fixtures not following
/// these conventions.
const mediaKinds = {
  ReportKind.mediaOutsideVersion,
  ReportKind.missingMedia,
  ReportKind.externalMedia,
  ReportKind.recordPathNotMedia,
  ReportKind.renderFileForm,
};

/// Issues of [result] other than [mediaKinds].
Map<ReportKind, List<ReportItem>> layoutIssues(ScanResult result) => {
  for (final MapEntry(:key, :value) in result.issues.items.entries)
    if (!mediaKinds.contains(key)) key: value,
};

/// Paths of the issues of [result] other than [mediaKinds], by kind then
/// path.
List<String> issuePaths(ScanResult result) => [
  for (final (kind, items) in result.issues.sections)
    if (!mediaKinds.contains(kind)) ...items.map((i) => i.path),
];

/// Storage recording the paths read.
final class CountingStorage implements RepositoryStorage {
  CountingStorage(this.inner);

  final RepositoryStorage inner;
  final reads = <String>[];

  @override
  Future<List<StorageEntry>> list(String dir, {bool recursive = false}) =>
      inner.list(dir, recursive: recursive);

  @override
  Future<StorageEntry?> stat(String path) => inner.stat(path);

  @override
  Stream<List<int>> read(String path) {
    reads.add(path);
    return inner.read(path);
  }

  @override
  Future<void> write(String path, Stream<List<int>> content) =>
      inner.write(path, content);

  @override
  Future<void> append(String path, List<int> bytes) =>
      inner.append(path, bytes);

  @override
  Future<void> move(String from, String to) => inner.move(from, to);

  @override
  Future<void> createDirectory(String path) => inner.createDirectory(path);

  @override
  Future<void> delete(String path) => inner.delete(path);

  @override
  Future<void> deleteEmptyDirectory(String path) =>
      inner.deleteEmptyDirectory(path);

  @override
  Future<void> setModified(String path, DateTime modified) =>
      inner.setModified(path, modified);
}

void main() {
  late Directory root;
  late MountedFolderStorage storage;

  final unknown = File('$fixtures/tracks.rpp').readAsStringSync();
  final adoptedId = VersionId.generate();
  final adopted = setExtState(
    unknown,
    VersionMetadata.section,
    VersionMetadata(
      id: adoptedId,
      owner: MemberId.generate(),
      label: 'chorus B',
    ).toExtState(),
  );

  void put(String path, [String content = '']) {
    final f = File(p.joinAll([root.path, ...path.split('/')]));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  bool exists(String path) =>
      File(p.joinAll([root.path, ...path.split('/')])).existsSync();

  Library library(Layout? layout) => Library(
    id: LibraryId.generate(),
    mode: LibraryMode.local,
    layout: layout,
  );

  /// The version folder [folder] of a layout title, its project named
  /// [file] (`<folder>.RPP` by default).
  Version version(String folder, [String? file]) => Version(
    fileName: 'Versions/$folder/${file ?? '$folder.RPP'}',
    folder: folder,
    modified: DateTime(2026),
    size: 0,
  );

  setUp(() {
    root = Directory.systemTemp.createTempSync('reaharvest_repo_');
    storage = MountedFolderStorage(root.path);
  });

  tearDown(() => root.deleteSync(recursive: true));

  group('MountedFolderStorage', () {
    test('writes atomically, lists with / paths and moves', () async {
      await storage.write('a/b/c.txt', Stream.value(utf8.encode('hi')));
      final entries = await storage.list('', recursive: true);
      expect(
        entries.map((e) => e.path),
        containsAll(['a', 'a/b', 'a/b/c.txt']),
      );
      expect((await storage.stat('a/b/c.txt'))!.size, 2);
      expect(await storage.stat('missing'), isNull);
      await storage.move('a/b/c.txt', 'a/.trash/c.txt');
      expect(exists('a/.trash/c.txt'), isTrue);
      expect(exists('a/b/c.txt'), isFalse);
      await storage.write('a/b/c.txt', Stream.value(utf8.encode('x')));
      expect(
        () => storage.move('a/b/c.txt', 'a/.trash/c.txt'),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('removes an empty folder only (#304)', () async {
      await storage.createDirectory('a/empty');
      await storage.write('a/full/x.txt', Stream.value(utf8.encode('x')));

      await storage.deleteEmptyDirectory('a/empty');
      await expectLater(
        storage.deleteEmptyDirectory('a/full'),
        throwsA(isA<FileSystemException>()),
      );

      expect(await storage.stat('a/empty'), isNull);
      expect(exists('a/full/x.txt'), isTrue);
    });

    test('appends to a file, created with its folders', () async {
      await storage.append('a/b/log.jsonl', utf8.encode('one\n'));
      await storage.append('a/b/log.jsonl', utf8.encode('two\n'));
      expect(
        File(p.join(root.path, 'a', 'b', 'log.jsonl')).readAsStringSync(),
        'one\ntwo\n',
      );
    });

    test(
      'hides dot-prefixed files and folders on Windows (SPEC §3.2)',
      () async {
        bool hidden(String path) => windows.isHidden(p.join(root.path, path));

        await storage.write('.library.json', Stream.value(utf8.encode('{}')));
        await storage.write('a/.node.json', Stream.value(utf8.encode('{}')));
        // Rewriting replaces the file: it must stay hidden.
        await storage.write('a/.node.json', Stream.value(utf8.encode('{ }')));
        await storage.createDirectory('.collab/m1');
        await storage.write('a/b.rpp', Stream.value(utf8.encode('')));
        await storage.move('a/b.rpp', 'a/.trash/b.rpp');
        await storage.append('.migration/s/journal.jsonl', [10]);

        expect(hidden('.library.json'), isTrue);
        expect(hidden('a/.node.json'), isTrue);
        expect(hidden('.collab'), isTrue);
        expect(hidden('a/.trash'), isTrue);
        expect(hidden('a'), isFalse);
        expect(hidden('.collab/m1'), isFalse);
        expect(hidden('a/.trash/b.rpp'), isFalse);
        expect(hidden('.migration'), isTrue);
      },
      testOn: 'windows',
    );
  });

  group('conventions', () {
    test('exclusions are case-insensitive', () {
      for (final name in [
        'song.RPP-BAK',
        'song-2024-01-02_1030.rpp-bak',
        'a.wav.reapeaks',
        'x.rpp-undo',
        'x.RPP-PROX',
        'x.reapindex',
        '.DS_Store',
        '._song.rpp',
        'Desktop.ini',
        'Thumbs.db',
        'doc.gdoc',
      ]) {
        expect(isExcludedFile(name), isTrue, reason: name);
      }
      expect(isExcludedFile('song.RPP'), isFalse);
      expect(isProjectFile('song.RPP'), isTrue);
      expect(isProjectFile('song.rpp-bak'), isFalse);
      expect(isExcludedFolder('Backups'), isTrue);
    });
  });

  group('layout scan', () {
    test('finds titles, versions, to sort and to adopt', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', adopted);
      put('band/album/song/Versions/v2/v2.RPP', unknown);
      put('band/album/song/Versions/v2/v2.rpp-bak', unknown);
      put(
        'band/album/song/Versions/v2/Backups/v2-2024-01-02_1030.rpp',
        unknown,
      );
      put('band/album/song/Versions/v2/.history/old.rpp', unknown);
      put('band/album/song/Versions/v2/Media/a.wav');
      put('band/album/song/Versions/v2/Media/sub.rpp', unknown);
      put('band/album/song/Versions/v2/old-takes/notes.txt');
      put('band/album/song/Versions/v2/old-takes/take.rpp', unknown);
      put('band/album/song/Alice/mix/a.rpp', unknown);
      put('band/album/song/Assets/notes.rpp', unknown);
      put('band/album/song/.trash/old/old.rpp', unknown);
      put('band/album/song/loose.rpp', unknown);
      put('band/_Unassigned/other/Versions/v1/v1.rpp', unknown);
      put('band/_Unassigned/other/Versions/copy/copy.rpp', adopted);
      put('band/loose.rpp', unknown);
      put('root.rpp', unknown);
      put('.collab/x.rpp', unknown);

      final result = await scan(storage, lib);

      expect(result.titles.map((t) => t.path), [
        'band/_Unassigned/other',
        'band/album/song',
      ]);
      final song = result.titles[1];
      expect(song.levels, {
        'artist': 'band',
        'album': 'album',
        'title': 'song',
      });
      expect(song.libraryId, lib.id);
      expect(song.versions.map((v) => v.fileName), [
        'Versions/v1/v1.rpp',
        'Versions/v2/v2.RPP',
      ]);
      expect(song.versions.map((v) => v.folder), ['v1', 'v2']);
      expect(song.versions[0].isAdopted, isTrue);
      expect(song.versions[1].isAdopted, isFalse);
      expect(layoutIssues(result), {
        ReportKind.projectTooShallow: [
          for (final path in ['band/loose.rpp', 'root.rpp'])
            ReportItem.misplaced(path, level: lib.layout!.leaf),
        ],
        // At any depth, whatever the folders in between.
        ReportKind.projectInTitleFolder: [
          for (final path in [
            'Alice/mix/a.rpp',
            'Versions/v2/old-takes/take.rpp',
            'loose.rpp',
          ])
            ReportItem('band/album/song/$path'),
        ],
        ReportKind.duplicateVersionId: [
          for (final path in [
            'band/_Unassigned/other/Versions/copy/copy.rpp',
            'band/album/song/Versions/v1/v1.rpp',
          ])
            ReportItem(path, adoptedId),
        ],
        ReportKind.otherFile: [
          const ReportItem('band/album/song/Versions/v2/old-takes/notes.txt'),
        ],
      });
      expect(result.toAdopt.map((e) => '${e.$1.path}/${e.$2.fileName}'), [
        'band/_Unassigned/other/Versions/v1/v1.rpp',
        'band/album/song/Versions/v2/v2.RPP',
      ]);
      // One candidate per title, every project in or below it included;
      // projects above the title level grouped by folder.
      expect(
        {
          for (final c in result.candidates)
            c.root: [c.title, ...c.versions.map((v) => v.fileName)],
        },
        {
          '': [null, 'root.rpp'],
          'band': [null, 'loose.rpp'],
          'band/_Unassigned/other': [
            'band/_Unassigned/other',
            'Versions/copy/copy.rpp',
            'Versions/v1/v1.rpp',
          ],
          'band/album/song': [
            'band/album/song',
            'Alice/mix/a.rpp',
            'Versions/v1/v1.rpp',
            'Versions/v2/old-takes/take.rpp',
            'Versions/v2/v2.RPP',
            'loose.rpp',
          ],
        },
      );
      expect(
        result.candidates.last.issues.items.keys,
        unorderedEquals([
          ReportKind.projectInTitleFolder,
          ReportKind.duplicateVersionId,
          ReportKind.otherFile,
          ...mediaKinds.where(result.candidates.last.issues.items.containsKey),
        ]),
      );
    });

    test('a project in Versions/Versions is to sort', () async {
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('band/album/song/Versions/versions/x.rpp', unknown);

      final result = await scan(storage, library(Layout.classic()));

      expect(result.titles.single.versions.map((v) => v.fileName), [
        'Versions/v1/v1.rpp',
      ]);
      expect(layoutIssues(result)[ReportKind.projectInTitleFolder], [
        const ReportItem('band/album/song/Versions/versions/x.rpp'),
      ]);
    });

    test('sizes a version by every file of its folder, by kind', () async {
      final lib = library(Layout.classic());
      const project = blankProject;
      put('band/album/song/Versions/v1/v1.rpp', project);
      put('band/album/song/Versions/v1/v1.rpp-bak', 'b' * 7);
      put('band/album/song/Versions/v1/Media/a.wav', 'a' * 100);
      put('band/album/song/Versions/v1/Media/a.wav.reapeaks', 'x' * 1000);
      put('band/album/song/Versions/v1/Renders/mix.wav', 'r' * 30);
      put('band/album/song/Versions/v1/.history/v1 old.rpp', 'h' * 2000);
      put('band/album/song/Versions/v1/Backups/v1-2026.rpp', 'k' * 40);
      put('band/album/song/Versions/v1/notes.txt', 'n' * 3);
      put('band/album/song/Versions/v2/v2.rpp', project);
      put('band/album/song/Assets/score.pdf', 'x' * 1000);
      final counting = CountingStorage(storage);

      final first = await scan(counting, lib);
      final v1 = first.titles.single.versions.first;
      expect(v1.sizes, {
        SizeCategory.project: project.length,
        SizeCategory.reaperBackups: 47,
        SizeCategory.media: 1100,
        SizeCategory.renders: 30,
        SizeCategory.history: 2000,
        SizeCategory.other: 3,
      });
      expect(v1.size, project.length + 3180);
      expect(first.titles.single.versions.last.sizes, {
        SizeCategory.project: project.length,
      });

      // A backup point added: the size follows, the project is not read
      // again.
      put('band/album/song/Versions/v1/.history/v1 new.rpp', 'h' * 5);
      counting.reads.clear();
      final second = await scan(counting, lib, previous: first);
      expect(counting.reads, isEmpty);
      final again = second.titles.single.versions.first;
      expect(again.sizes[SizeCategory.history], 2005);
      expect(again.size, project.length + 3185);
    });

    test(
      'sizes the trash of a title and counts its versions and backups',
      () async {
        final lib = library(Layout.classic());
        put('band/album/song/Versions/v1/v1.rpp', blankProject);
        put('band/album/song/.trash/old/old.rpp', 'p' * 50);
        put('band/album/song/.trash/old/Media/a.wav', 'a' * 100);
        put('band/album/song/.trash/note.txt', 'n' * 3);
        put('band/album/song/Versions/v1/.history/b1.rpp', 'h');
        put('band/album/song/Versions/v1/.history/b2.rpp', 'h');

        final title = (await scan(storage, lib)).titles.single;
        expect(title.trashSize, 153);
        expect(title.trashedVersions, 1);
        expect(title.backupCount, 2);
      },
    );

    test('a reserved folder of a title is never a version', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      // Pool of the former layout, renders, REAPER backups at title level.
      put('band/album/song/Media/sub.rpp', unknown);
      put('band/album/song/renders/r.rpp', unknown);
      put('band/album/song/Backups/b.rpp', unknown);

      final result = await scan(storage, lib);

      expect(result.titles.single.versions.map((v) => v.folder), ['v1']);
      expect(issuePaths(result), isEmpty);
    });

    test('writes missing node files and keeps ids on rescan', () async {
      final lib = library(Layout.classic());
      put('band/album/song/v1.rpp', adopted);

      final first = await scan(storage, lib);
      expect(
        first.nodes.keys,
        unorderedEquals(['band', 'band/album', 'band/album/song']),
      );
      expect(exists('band/album/song/.node.json'), isTrue);
      expect(exists('.node.json'), isFalse);
      final saved = jsonDecode(
        File(p.join(root.path, 'band', 'album', 'song', '.node.json'))
            .readAsStringSync(),
      );
      expect(saved['level'], 'title');
      expect(saved['nodeId'], first.titles.single.id);

      final second = await scan(storage, lib);
      expect(second.titles.single.id, first.titles.single.id);
      expect(second.nodes['band']!.id, first.nodes['band']!.id);
    });

    test('sends folders with a wrong node level to sort', () async {
      final lib = library(Layout.classic());
      put('band/album/.node.json', '{"nodeId":"${newUlid()}","level":"title"}');
      put('band/album/song/Versions/v1/v1.rpp', unknown);

      final result = await scan(storage, lib);

      expect(result.titles, isEmpty);
      expect(layoutIssues(result), {
        ReportKind.outsideLayout: [
          const ReportItem.misplaced('band/album', level: LayoutLevel('album')),
        ],
      });
      expect(result.corrupted, isEmpty);
    });

    test('lists no file beside an unreadable project', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('loose/bad.rpp', r'<REAPER_PROJECT  <TRACK');
      put('loose/sample.wav', 'x');
      put('free/sample.wav', 'x');

      final result = await scan(storage, lib);

      expect(result.issues.items[ReportKind.fileOutsideTitle], [
        const ReportItem('free/sample.wav'),
      ]);
    });

    test('Unsorted is reserved only directly in a title', () async {
      final lib = library(Layout.classic());
      put('Unsorted/demo.rpp', unknown);
      put('band/album/Unsorted/Versions/v1/v1.rpp', unknown);

      final result = await scan(storage, lib);

      // A root folder is a level; a title may be named Unsorted.
      expect(result.titles.map((t) => t.path), ['band/album/Unsorted']);
      expect(result.candidates.map((c) => c.root), contains('Unsorted'));
    });

    test('a title named Unsorted still gets its To sort card', () async {
      final lib = library(Layout.classic());
      put('band/album/Unsorted/Versions/v1/v1.rpp', unknown);
      put('band/album/Unsorted/loose.rpp', unknown);

      final result = await scan(storage, lib);

      expect(result.titles.map((t) => t.path), ['band/album/Unsorted']);
      final candidate = result.candidates.singleWhere(
        (c) => c.root == 'band/album/Unsorted',
      );
      expect(candidate.issues.items, contains(ReportKind.projectInTitleFolder));
    });

    test('lists no file in the subfolders of an unreadable project', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('loose/bad.rpp', r'<REAPER_PROJECT  <TRACK');
      put('loose/Audio/kick.wav', 'x');
      put('free/sample.wav', 'x');

      final result = await scan(storage, lib);

      expect(result.issues.items[ReportKind.fileOutsideTitle], [
        const ReportItem('free/sample.wav'),
      ]);
    });

    test('lists no file under an unreadable project at the root', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('bad.rpp', r'<REAPER_PROJECT  <TRACK');
      put('Audio/x.wav', 'x');

      final result = await scan(storage, lib);

      expect(result.issues.items[ReportKind.fileOutsideTitle], isNull);
    });

    test(
      'the Unsorted folder of a title placed too high is reserved',
      () async {
        final lib = library(Layout.classic());
        put(
          'band/Song/.node.json',
          '{"nodeId":"${newUlid()}","level":"title"}',
        );
        put('band/Song/Versions/v1/v1.rpp', unknown);
        put('band/Song/Unsorted/old.rpp', unknown);

        final result = await scan(storage, lib);

        final names = [
          for (final c in result.candidates)
            for (final v in c.versions) '${c.root}|${v.fileName}',
        ];
        expect(names.where((n) => n.contains('old.rpp')), isEmpty);
      },
    );

    test('reports corrupted node and project files', () async {
      final lib = library(Layout.classic());
      put('other/broken/.node.json', 'not json');
      put('other/broken/song/Versions/v1/v1.rpp', unknown);
      put('other/shape/.node.json', '["array"]');
      put('other/shape/song/Versions/v1/v1.rpp', unknown);
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('band/album/song/Versions/bad/bad.rpp', r'<REAPER_PROJECT  <TRACK');

      final result = await scan(storage, lib);

      expect(result.titles.single.versions.map((v) => v.fileName), [
        'Versions/v1/v1.rpp',
      ]);
      expect(issuePaths(result), isEmpty);
      expect(result.corrupted, [
        'band/album/song/Versions/bad/bad.rpp',
        'other/broken/.node.json',
        'other/shape/.node.json',
      ]);
    });

    test('folders without projects are not nodes (#54)', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('band/album/song/Assets/old/old.rpp', unknown);
      put('band/album/other/Assets/old/old.rpp', unknown);
      put('band/album/other/Versions/v1/Media/sub.rpp', unknown);
      put('band/audio-files/kick.wav', 'x');
      put('band/render/sub/mix.wav', 'x');
      put('band/album/empty/notes.txt', 'x');
      // Misplaced project with its own media folder at the album level.
      put('proj/proj.rpp', unknown);
      put('proj/Media/peaks/kick.reapeaks', 'x');
      put('proj/Media/peaks/song/stray.rpp', unknown);

      final result = await scan(storage, lib);

      expect(result.titles.map((t) => t.path), ['band/album/song']);
      expect(result.nodes.keys.toSet(), {
        'band',
        'band/album',
        'band/album/song',
        'proj',
      });
      expect(issuePaths(result), [
        'proj/proj.rpp',
        // Outside any title.
        'band/album/empty/notes.txt',
        'band/audio-files/kick.wav',
        'band/render/sub/mix.wav',
      ]);
      for (final dir in [
        'band/audio-files',
        'band/render',
        'band/render/sub',
        'band/album/empty',
        'proj/Media',
        'proj/Media/peaks',
        'proj/Media/peaks/song',
      ]) {
        expect(exists('$dir/.node.json'), isFalse, reason: dir);
      }
      expect(exists('band/album/empty/Media'), isFalse);
    });

    test('a title whose versions are all in its trash stays a title', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      final first = await scan(storage, lib);
      final id = first.titles.single.id;
      await deleteVersion(
        storage,
        'band/album/song',
        first.titles.single.versions.single,
      );

      final second = await scan(storage, lib, previous: first);

      expect(second.titles.single.id, id);
      expect(second.titles.single.versions, isEmpty);
      expect(second.orphanNodes, isEmpty);

      await purgeTrash(storage, 'band/album/song', [
        'band/album/song/.trash/v1',
      ]);
      final third = await scan(storage, lib, previous: second);
      expect(third.titles, isEmpty);
      expect(third.orphanNodes, [
        'band/.node.json',
        'band/album/.node.json',
        'band/album/song/.node.json',
      ]);
      expect(exists('band/album/song/.node.json'), isTrue);
    });

    test('a title whose versions have backups only stays a title', () async {
      final lib = library(Layout.classic());
      put(
        'band/album/song/Versions/v1/.history/v1 2026-01-01 000000.rpp',
        unknown,
      );
      put('band/album/deep/v1/sub/.history/v1.rpp', unknown);

      final result = await scan(storage, lib);

      expect(result.titles.map((t) => t.path), ['band/album/song']);
      expect(result.titles.single.versions, isEmpty);
    });

    test('reports node files of folders that are not nodes', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('band/audio-files/.node.json', '{"nodeId": "01X", "level": "album"}');
      put('band/audio-files/kick.wav', 'x');

      final result = await scan(storage, lib);

      expect(result.orphanNodes, ['band/audio-files/.node.json']);
      expect(result.corrupted, isEmpty);
      expect(result.nodes.containsKey('band/audio-files'), isFalse);
      expect(exists('band/audio-files/.node.json'), isTrue);
    });

    test(
      'an Unsorted folder of a title is neither a version nor a node',
      () async {
        final lib = library(Layout.classic());
        put('band/album/song/Versions/v1/v1.rpp', unknown);
        put('band/album/song/Unsorted/old.rpp', unknown);
        put('band/album/song/unsorted/.node.json', '{"nodeId": "01X"}');
        put('band/album/song/Unsorted/notes.txt', 'x');
        // Not the Unsorted folder of a title: an orphan node file.
        put('Unsorted/.node.json', '{"nodeId": "01Y"}');

        final result = await scan(storage, lib);

        expect(result.titles.single.versions.map((v) => v.folder), ['v1']);
        expect(result.orphanNodes, ['Unsorted/.node.json']);
        expect(issuePaths(result), isEmpty);
      },
    );

    test('reports the files outside any title', () async {
      final lib = library(Layout.classic());
      const loose = '''
<REAPER_PROJECT 0.1 "7.0" 0
  <TRACK
    <ITEM
      <SOURCE WAVE
        FILE "media/kick.wav"
      >
    >
  >
>
''';
      put('.library.json', '{}');
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('band/album/song/notes.txt', 'in the title');
      put('readme.txt', 'x');
      put('band/cover.jpg', 'x');
      put('band/old/.node.json', '{"nodeId": "01X", "level": "album"}');
      put('band/Thumbs.db', 'excluded');
      // A project above the title level, its media and a file beside it.
      put('band/loose.rpp', loose);
      put('band/media/kick.wav', 'x');
      put('band/todo.txt', 'x');

      final result = await scan(storage, lib);

      expect(result.issues.items[ReportKind.fileOutsideTitle], [
        const ReportItem('band/cover.jpg'),
        const ReportItem('band/todo.txt'),
        const ReportItem('readme.txt'),
      ]);
      expect(result.orphanNodes, ['band/old/.node.json']);
    });

    test('reports the other files of the title candidates', () async {
      final lib = library(Layout.classic());
      put('.library.json', '{}');
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('band/album/song/score.pdf', 'x');
      put('band/album/song/Alice/ir.wav', 'media');
      put('band/album/song/Alice/lyrics.txt', 'x');
      put('band/album/song/Versions/v1/Media/readme.txt', 'x');
      put('band/album/song/Versions/v1/Backups/old.txt', 'x');
      put('band/album/song/Versions/v1/v1.rpp-bak', 'x');
      put('band/album/song/Assets/cover.jpg', 'x');
      put('band/album/song/Unsorted/a.txt', 'x');
      put('band/album/song/.trash/b.txt', 'x');
      put('band/album/song/.node.json', '{"nodeId": "01X", "level": "title"}');
      // Above the title level: no title holds it.
      put('band/loose.rpp', unknown);
      put('band/todo.txt', 'x');

      final result = await scan(storage, lib);

      expect(result.issues.items[ReportKind.otherFile], [
        const ReportItem('band/album/song/Alice/lyrics.txt'),
        const ReportItem('band/album/song/score.pdf'),
      ]);
    });

    test('lists no other file beside an unreadable project', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      put('band/album/song/score.pdf', 'x');
      put('band/album/song/old/bad.rpp', r'<REAPER_PROJECT  <TRACK');
      put('band/album/song/old/ir.txt', 'x');
      put('band/album/song/old/deep/notes.txt', 'x');

      final result = await scan(storage, lib);

      expect(result.issues.items[ReportKind.otherFile], [
        const ReportItem('band/album/song/score.pdf'),
      ]);
    });

    group('leftovers (#304)', () {
      const title = 'band/album/song';
      // References a take, and names an impulse response in a plugin state.
      const project = '''
<REAPER_PROJECT 0.1 "7.0" 0
  RECORD_PATH "Media" ""
  <TRACK
    <ITEM
      <SOURCE WAVE
        FILE "..\\..\\takes\\used.wav"
      >
    >
    <FXCHAIN
      <VST "VST: ReaVerb" reaverb.dll 0 "" 0
        hall.wav
      >
    >
  >
>
''';

      void dir(String path) =>
          Directory(p.joinAll([root.path, ...path.split('/')]))
              .createSync(recursive: true);

      List<ReportItem>? leftovers(ScanResult result) =>
          result.issues.items[ReportKind.leftover];

      test('are reported with their size, the kept files aside', () async {
        final lib = library(Layout.classic());
        put('$title/Versions/v1/v1.rpp', project);
        put('$title/x.reapeaks', 'peaks');
        put('$title/Drafting/old.wav', 'abc');
        put('$title/Drafting/sub/p.reapeaks', 'de');
        dir('$title/Empty/inner');
        put('$title/Versions/stray/n.reapeaks', 'n');
        put('$title/Versions/y.reapeaks', 'y');
        // Kept: referenced, named by a plugin, an other file, system and
        // node files, the reserved folders, a project and what is beside.
        put('$title/takes/used.wav', 'u');
        put('$title/plugins/hall.wav', 'h');
        put('$title/score.pdf', 's');
        put('$title/desktop.ini', 'd');
        put('$title/Assets/a.wav', 'a');
        put('$title/Unsorted/b.wav', 'b');
        put('$title/.trash/c.wav', 'c');
        put('$title/Blocked/q.rpp', unknown);
        put('$title/Blocked/q.reapeaks', 'q');

        final result = await scan(storage, lib);

        expect(leftovers(result), [
          const ReportItem('$title/Drafting', '5'),
          const ReportItem('$title/Empty', '0'),
          const ReportItem('$title/Versions/stray', '1'),
          const ReportItem('$title/Versions/y.reapeaks', '1'),
          const ReportItem('$title/x.reapeaks', '5'),
        ]);
        final v1 = result.titles.single.versions.single;
        expect(v1.namedFiles, ['hall.wav']);
        // The title scan finds the same.
        final again = await scanTitle(
          storage,
          lib,
          result.titles.single,
          stored: result,
        );
        expect(again.issues.items[ReportKind.leftover], leftovers(result));
      });

      test('the names a plugin holds are kept with the version', () async {
        final lib = library(Layout.classic());
        put('$title/Versions/v1/v1.rpp', project);
        put('$title/plugins/hall.wav', 'h');
        final counting = CountingStorage(storage);
        final first = await scan(counting, lib);
        counting.reads.clear();

        final second = await scan(counting, lib, previous: first);

        expect(counting.reads, isNot(contains('$title/Versions/v1/v1.rpp')));
        expect(second.titles.single.versions.single.namedFiles, ['hall.wav']);
        expect(leftovers(second), isNull);
      });

      test('a project beside them keeps them in place', () async {
        final lib = library(Layout.classic());
        put('$title/loose.rpp', unknown);
        put('$title/loose.reapeaks', 'l');
        dir('$title/Empty');
        put('$title/Versions/v1/v1.rpp', unknown);
        put('$title/Versions/v2.rpp', unknown);
        put('$title/Versions/v2.reapeaks', 'l');

        final result = await scan(storage, lib);

        expect(leftovers(result), isNull);
      });

      test('an unreadable project keeps what is around it', () async {
        final lib = library(Layout.classic());
        const bad = '<REAPER_PROJECT  <TRACK';
        put('$title/Versions/v1/v1.rpp', unknown);
        put('$title/Old/bad.rpp', bad);
        put('$title/Old/x.reapeaks', 'x');
        dir('$title/Old/empty');
        put('$title/y.reapeaks', 'y');

        final inFolder = await scan(storage, lib);
        put('$title/root.rpp', bad);
        final atRoot = await scan(storage, lib);

        expect(inFolder.corrupted, contains('$title/Old/bad.rpp'));
        expect(leftovers(inFolder), [
          const ReportItem('$title/y.reapeaks', '1'),
        ]);
        // Beside it, every entry of the title folder stays.
        expect(leftovers(atRoot), isNull);
      });

      test('a title whose leftovers are in Unsorted is not listed', () async {
        final lib = library(Layout.classic());
        put('$title/Versions/v1/v1.rpp', blankProject);
        put('$title/Versions/v1/Media/.keep.wav', '');
        put('$title/Unsorted/Drafting/x.reapeaks', 'x');
        put('$title/Unsorted/old.wav', 'o');

        final result = await scan(storage, lib);

        expect(leftovers(result), isNull);
        expect(
          result.candidates.single.issues.items.keys.where(
            (k) => !mediaKinds.contains(k),
          ),
          isEmpty,
        );
      });

      test('none above the title level', () async {
        final lib = library(Layout.classic());
        put('band/loose.rpp', unknown);
        put('band/loose.reapeaks', 'l');

        final result = await scan(storage, lib);

        expect(leftovers(result), isNull);
      });
    });

    test('a free tree reports no file outside any title', () async {
      put('a/a.rpp', unknown);
      put('readme.txt', 'x');

      final result = await scan(storage, library(null));

      expect(result.issues.items[ReportKind.fileOutsideTitle], isNull);
    });

    test('is incremental by size and mtime', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', adopted);
      put('band/album/song/Versions/v2/v2.rpp', unknown);
      final counting = CountingStorage(storage);

      final first = await scan(counting, lib);
      counting.reads.clear();
      final second = await scan(counting, lib, previous: first);
      expect(counting.reads, isEmpty);
      expect(
        second.titles.single.versions[0].metadata?.id,
        first.titles.single.versions[0].metadata?.id,
      );

      put('band/album/song/Versions/v2/v2.rpp', adopted);
      final third = await scan(counting, lib, previous: second);
      expect(counting.reads, ['band/album/song/Versions/v2/v2.rpp']);
      expect(third.toAdopt, isEmpty);
    });

    test('reports media, record path and render target issues', () async {
      final lib = library(Layout.classic());
      String project(String record, String render, List<String> media) => [
        '<REAPER_PROJECT 0.1 "7.84/win64" 0',
        '  RECORD_PATH "$record" ""',
        '  RENDER_FILE "$render"',
        '  <TRACK',
        for (final m in media) ...[
          '    <ITEM',
          '      <SOURCE WAVE',
          '        FILE "$m"',
          '      >',
          '    >',
        ],
        '  >',
        '>',
      ].join('\n');
      // Paths resolve from the version folder.
      put('band/album/song/Versions/good/Media/a.wav', 'a');
      put('band/album/song/Versions/bad/Media/a.wav', 'a');
      put('band/album/song/Versions/bad/audio-files/b.wav', 'b');
      put(
        'band/album/song/Versions/good/good.rpp',
        project('Media', r'Renders\mix.wav', [r'Media\a.wav', r'media\A.WAV']),
      );
      put(
        'band/album/song/Versions/bad/bad.rpp',
        project('audio-files', r'.\render', [
          r'Media\a.wav',
          r'.\audio-files\b.wav',
          r'..\good\Media\a.wav',
          r'Media\gone.wav',
          r'C:\Users\someone\c.wav',
          r'..\..\..\..\..\..\d.wav',
        ]),
      );
      put('band/album/song/Versions/blank/blank.rpp', project('', '', []));

      final counting = CountingStorage(storage);
      final first = await scan(counting, lib);

      const bad = 'band/album/song/Versions/bad/bad.rpp';
      const blank = 'band/album/song/Versions/blank/blank.rpp';
      final expected = {
        ReportKind.mediaOutsideVersion: [
          const ReportItem(
            bad,
            '.\\audio-files\\b.wav\n..\\good\\Media\\a.wav',
          ),
        ],
        ReportKind.missingMedia: [const ReportItem(bad, r'Media\gone.wav')],
        ReportKind.externalMedia: [
          const ReportItem(
            bad,
            'C:\\Users\\someone\\c.wav\n..\\..\\..\\..\\..\\..\\d.wav',
          ),
        ],
        ReportKind.recordPathNotMedia: [
          const ReportItem(bad, 'audio-files'),
          const ReportItem(blank, ''),
        ],
        ReportKind.renderFileForm: [
          const ReportItem(bad, r'.\render'),
          const ReportItem(blank, ''),
        ],
      };
      expect(first.issues.items, expected);

      // Unchanged projects are not read again: their references come from
      // the previous scan, checked against the files present now.
      put('band/album/song/Versions/bad/Media/gone.wav', 'g');
      counting.reads.clear();
      final second = await scan(counting, lib, previous: first);
      expect(counting.reads, isEmpty);
      expect(second.issues.items[ReportKind.missingMedia], isNull);
      expect(
        second.issues.items[ReportKind.mediaOutsideVersion],
        expected[ReportKind.mediaOutsideVersion],
      );
    });

    test('runs in an isolate', () async {
      put('band/album/song/Versions/v1/v1.rpp', adopted);
      final result = await scanFolder(root.path, library(Layout.classic()));
      expect(result.titles.single.versions.single.isAdopted, isTrue);
    });
  });

  group('title candidates', () {
    const song = 'band/album/song';
    const alice = Member(MemberId('alice'), 'Alice');

    /// Issues of the candidate at [root] other than [mediaKinds].
    Map<ReportKind, List<ReportItem>> issuesOf(ScanResult result, String root) {
      final candidate = result.candidates.singleWhere((c) => c.root == root);
      return {
        for (final MapEntry(:key, :value) in candidate.issues.items.entries)
          if (!mediaKinds.contains(key)) key: value,
      };
    }

    test(
      'gathers every project of a title folder, one issue per problem',
      () async {
        final lib = library(Layout.classic()).withMembers(const [alice]);
        put('$song/Versions/v1/v1.rpp', unknown);
        put('$song/Alice/v2/v2.rpp', unknown);
        put('$song/Alice/mixing/m1.rpp', unknown);
        put('$song/Alice/mixing/m2.rpp', unknown);
        put('$song/Drafting/Alice/v1/x.rpp', unknown);
        put('$song/Mix/Mix.rpp', unknown);
        put('$song/done/d.rpp', unknown);
        put('$song/loose.rpp', unknown);
        // A version folder of the former structure, a project directly in
        // `Versions/` (case aside): in no version folder.
        put('$song/old/old.rpp', unknown);
        put('$song/Versions/direct.rpp', unknown);
        put('$song/Versions/v3/a.rpp', unknown);
        put('$song/Versions/v3/b.rpp', unknown);
        put('$song/Versions/v1/takes/t.rpp', unknown);
        put('$song/Assets/kept.rpp', unknown);
        put('$song/Versions/v1/Media/sub.rpp', unknown);

        final result = await scan(storage, lib);

        final candidate = result.candidates.single;
        expect(candidate.root, song);
        expect(candidate.title, song);
        expect(candidate.versions.map((v) => v.fileName), [
          'Alice/mixing/m1.rpp',
          'Alice/mixing/m2.rpp',
          'Alice/v2/v2.rpp',
          'Drafting/Alice/v1/x.rpp',
          'Mix/Mix.rpp',
          'Versions/direct.rpp',
          'Versions/v1/takes/t.rpp',
          'Versions/v1/v1.rpp',
          'Versions/v3/a.rpp',
          'Versions/v3/b.rpp',
          'done/d.rpp',
          'loose.rpp',
          'old/old.rpp',
        ]);
        expect(result.titles.single.versions.map((v) => v.fileName), [
          'Versions/v1/v1.rpp',
          'Versions/v3/a.rpp',
          'Versions/v3/b.rpp',
        ]);
        // Member, status or any other folders, at any depth: projects in no
        // version folder, the folders in between not reported.
        expect(issuesOf(result, song), {
          ReportKind.projectInTitleFolder: [
            for (final path in [
              'Alice/mixing/m1.rpp',
              'Alice/mixing/m2.rpp',
              'Alice/v2/v2.rpp',
              'Drafting/Alice/v1/x.rpp',
              'Mix/Mix.rpp',
              'Versions/direct.rpp',
              'Versions/v1/takes/t.rpp',
              'done/d.rpp',
              'loose.rpp',
              'old/old.rpp',
            ])
              ReportItem('$song/$path'),
          ],
          ReportKind.severalProjectsInVersion: [
            const ReportItem('$song/Versions/v3', 'a.rpp\nb.rpp'),
          ],
        });
        // The issues of the library hold those of its candidates.
        expect(layoutIssues(result), issuesOf(result, song));
      },
    );

    test('reports media outside the version folder', () async {
      final lib = library(Layout.classic());
      String project(List<String> media) => [
        '<REAPER_PROJECT 0.1 "7.84/win64" 0',
        '  RECORD_PATH "Media" ""',
        '  RENDER_FILE "Renders"',
        '  <TRACK',
        for (final m in media) ...[
          '    <ITEM',
          '      <SOURCE WAVE',
          '        FILE "$m"',
          '      >',
          '    >',
        ],
        '  >',
        '>',
      ].join('\n');
      put('$song/a.wav', 'a');
      put('$song/Versions/v2/Media/b.wav', 'b');
      put('$song/Alice/c.wav', 'c');
      put('$song/Versions/v1/Media/d.wav', 'd');
      put(
        '$song/Versions/v1/v1.rpp',
        project([
          r'Media\d.wav',
          r'..\..\a.wav',
          r'..\v2\Media\b.wav',
          r'..\..\Alice\c.wav',
        ]),
      );

      final result = await scan(storage, lib);

      expect(result.candidates.single.issues.items, {
        ReportKind.mediaOutsideVersion: [
          const ReportItem(
            '$song/Versions/v1/v1.rpp',
            '..\\..\\a.wav\n..\\v2\\Media\\b.wav\n..\\..\\Alice\\c.wav',
          ),
        ],
      });
    });

    test('groups the projects below a title placed too high', () async {
      final lib = library(Layout.classic()).withKnownValues(const [
        KnownValue('Band', [KnownValue('Album')]),
      ]);
      put('Band/Song/Versions/v/v.rpp', unknown);
      put('Band/Song/loose.rpp', unknown);
      put('Band/Song/Versions/v/sub/deep.rpp', unknown);
      put('Album/Other/Versions/v/v.rpp', unknown);
      put('Band/Album/x.rpp', unknown);

      final result = await scan(storage, lib);

      expect(
        {
          for (final c in result.candidates)
            c.root: [c.title, ...c.versions.map((v) => v.fileName)],
        },
        {
          'Album/Other': [null, 'Versions/v/v.rpp'],
          'Band/Album': [null, 'x.rpp'],
          'Band/Song': [
            'Band/Song',
            'Versions/v/sub/deep.rpp',
            'Versions/v/v.rpp',
            'loose.rpp',
          ],
        },
      );
      expect(
        issuesOf(result, 'Band/Song').keys,
        unorderedEquals([
          ReportKind.titleTooHigh,
          ReportKind.projectInTitleFolder,
        ]),
      );
      expect(issuesOf(result, 'Album/Other'), {
        ReportKind.misplacedLevel: [
          const ReportItem.misplaced(
            'Album',
            level: LayoutLevel('album'),
            target: 'Band/Album',
          ),
        ],
      });
      expect(issuesOf(result, 'Band/Album'), {
        ReportKind.projectTooShallow: [
          ReportItem.misplaced('Band/Album/x.rpp', level: lib.layout!.leaf),
        ],
      });
    });

    test(
      'matches a project moved by hand to the title knowing its id',
      () async {
        final lib = library(Layout.classic());
        put('$song/Versions/v1/v1.rpp', adopted);
        put('$song/Versions/v2/v2.rpp', unknown);
        final first = await scan(storage, lib);
        await setVersionStatus(storage, song, adoptedId, 'done');
        // Moved outside the application: into another title, and above the
        // title level.
        put('band/album/other/Versions/v1/v1.rpp', adopted);
        put('band/moved.rpp', adopted);
        File(p.joinAll([root.path, ...'$song/Versions/v1/v1.rpp'.split('/')]))
            .deleteSync();

        final result = await scan(storage, lib, previous: first);

        final other = result.candidates.singleWhere(
          (c) => c.root == 'band/album/other',
        );
        expect(other.title, 'band/album/other');
        expect(other.issues.items[ReportKind.knownVersionElsewhere], [
          ReportItem.misplaced(
            'band/album/other/Versions/v1/v1.rpp',
            level: lib.layout!.leaf,
            target: song,
          ),
        ]);
        final loose = result.candidates.singleWhere((c) => c.root == 'band');
        expect(loose.title, song);
        expect(loose.issues.items[ReportKind.knownVersionElsewhere], [
          ReportItem.misplaced(
            'band/moved.rpp',
            level: lib.layout!.leaf,
            target: song,
          ),
        ]);
        // Only the versions of titles are duplicates.
        expect(result.issues.items[ReportKind.duplicateVersionId], isNull);
        // A version still in its title is not known elsewhere.
        expect(
          issuesOf(result, song)[ReportKind.knownVersionElsewhere],
          isNull,
        );
      },
    );

    test('keeps in place a version its own title knows too', () async {
      final lib = library(Layout.classic());
      const copy = 'band/album/copy';
      put('$song/Versions/v1/v1.rpp', adopted);
      put('$song/Versions/v2/v2.rpp', unknown);
      put('$copy/v1/v1.rpp', adopted);
      await scan(storage, lib);
      await setVersionStatus(storage, song, adoptedId, 'done');
      await setVersionStatus(storage, copy, adoptedId, 'done');
      File(p.joinAll([root.path, ...'$song/Versions/v1/v1.rpp'.split('/')]))
          .deleteSync();

      final result = await scan(storage, lib);

      expect(result.issues.items[ReportKind.knownVersionElsewhere], isNull);
    });

    test(
      'lists the projects of a repository folder without node file',
      () async {
        final lib = library(Layout.classic());
        put('$song/Versions/v1/v1.rpp', adopted);

        final result = await scan(storage, lib, writeNodes: false);

        expect(result.titles, isEmpty);
        final candidate = result.candidates.single;
        expect(candidate.root, song);
        expect(candidate.title, isNull);
        expect(candidate.versions.single.metadata?.id, adoptedId);
      },
    );

    test('reads the projects of a candidate once', () async {
      final lib = library(Layout.classic());
      put('band/loose.rpp', adopted);
      final counting = CountingStorage(storage);

      final first = await scan(counting, lib);
      counting.reads.clear();
      final second = await scan(counting, lib, previous: first);

      expect(counting.reads, isEmpty);
      expect(second.candidates.single.versions.single.metadata?.id, adoptedId);
    });
  });

  group('statuses', () {
    test('are written to the title node file and read by the scan', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', adopted);
      final first = await scan(storage, lib);
      final versionId = first.titles.single.versions.single.metadata!.id;

      await setVersionStatus(storage, 'band/album/song', versionId, 'done');
      final saved = jsonDecode(
        File(p.join(root.path, 'band', 'album', 'song', '.node.json'))
            .readAsStringSync(),
      );
      expect(saved.keys, isNot(contains('status')));
      expect(saved['versionStatuses'], {versionId: 'done'});
      expect(saved['nodeId'], first.titles.single.id);

      final second = await scan(storage, lib, previous: first);
      final title = second.titles.single;
      // The title status is derived from its versions (SPEC §5.9).
      expect(title.status, 'done');
      expect(title.statusOf(title.versions.single), 'done');

      await setVersionStatus(storage, 'band/album/song', versionId, '');
      final cleared = (await scan(storage, lib, previous: second)).titles;
      expect(cleared.single.status, isNull);
      expect(cleared.single.versionStatuses, isEmpty);
      expect(
        File(p.join(root.path, 'band', 'album', 'song', '.node.json'))
            .readAsStringSync(),
        isNot(contains('tatus')),
      );
    });

    test('are kept for versions that no longer exist', () async {
      put('song/v1.rpp', unknown);
      await scan(storage, library(null));
      final gone = VersionId.generate();
      await setVersionStatus(storage, 'song', gone, 'idea');

      final title = (await scan(storage, library(null))).titles.single;
      expect(title.status, isNull);
      expect(title.versionStatuses, {gone: 'idea'});
      expect(title.statusOf(title.versions.single), isNull);
    });

    test('require an existing node file', () {
      expect(
        setVersionStatus(storage, 'missing', 'v', 'idea'),
        throwsA(isA<StateError>()),
      );
    });

    test('reject an invalid shape', () {
      for (final key in ['versionStatuses', 'versionLabels', 'versionOwners']) {
        expect(
          () => NodeFile.fromJson({
            'nodeId': newUlid(),
            'level': 'title',
            key: {'v': 1},
          }),
          throwsFormatException,
          reason: key,
        );
      }
      for (final tags in [
        'live',
        1,
        ['live', 2],
      ]) {
        expect(
          () => NodeFile.fromJson({
            'nodeId': newUlid(),
            'level': 'title',
            'tags': tags,
          }),
          throwsFormatException,
          reason: '$tags',
        );
      }
    });

    test('keep the tags of a title, none by default', () {
      final id = NodeId.generate();
      final bare = NodeFile(id, 'title');
      expect(bare.tags, isEmpty);
      expect(bare.toJson().keys, isNot(contains('tags')));
      final tagged = NodeFile.fromJson({
        'nodeId': id,
        'level': 'title',
        'tags': ['live', 'rehearsal'],
      });
      expect(tagged.tags, ['live', 'rehearsal']);
      expect(tagged.toJson()['tags'], ['live', 'rehearsal']);
      expect(tagged.withVersionStatus('V', 'idea').tags, ['live', 'rehearsal']);
      final messy = NodeFile.fromJson({
        'nodeId': id,
        'level': 'title',
        'tags': ['Live', 'live ', ''],
      });
      expect(messy.tags, ['Live']);
    });
  });

  group('tags', () {
    test('are written to the title node file and read by the scan', () async {
      final lib = library(Layout.classic());
      put('band/album/song/Versions/v1/v1.rpp', adopted);
      final first = await scan(storage, lib);
      expect(first.titles.single.tags, isEmpty);

      const dir = 'band/album/song';
      await addTitleTag(storage, dir, ' live ');
      await addTitleTag(storage, dir, 'Live');
      await addTitleTag(storage, dir, '');
      final node = await addTitleTag(storage, dir, 'standard C');
      expect(node.tags, ['live', 'standard C']);
      final saved = jsonDecode(
        File(p.join(root.path, 'band', 'album', 'song', '.node.json'))
            .readAsStringSync(),
      );
      expect(saved['tags'], ['live', 'standard C']);
      expect(saved['nodeId'], first.titles.single.id);

      // Nothing to change: the node file is not written again.
      final nodeFile = File(
        p.join(root.path, 'band', 'album', 'song', '.node.json'),
      );
      final before = DateTime(2020);
      nodeFile.setLastModifiedSync(before);
      await addTitleTag(storage, dir, 'STANDARD c');
      await removeTitleTag(storage, dir, 'absent');
      expect(nodeFile.lastModifiedSync(), before);

      final second = await scan(storage, lib, previous: first);
      expect(second.titles.single.tags, ['live', 'standard C']);

      expect((await removeTitleTag(storage, dir, 'LIVE ')).tags, [
        'standard C',
      ]);
      await removeTitleTag(storage, dir, 'standard C');
      final cleared = (await scan(storage, lib, previous: second)).titles;
      expect(cleared.single.tags, isEmpty);
      expect(
        File(p.join(root.path, 'band', 'album', 'song', '.node.json'))
            .readAsStringSync(),
        isNot(contains('tags')),
      );
    });

    test('require an existing node file', () {
      expect(
        addTitleTag(storage, 'missing', 'live'),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('version labels and owners', () {
    const title = 'band/album/song';
    const file = '$title/Versions/v1/v1.rpp';

    File project() => File(p.joinAll([root.path, ...file.split('/')]));

    Map<String, Object?> node() => (jsonDecode(
      File(p.joinAll([root.path, ...title.split('/'), '.node.json']))
          .readAsStringSync(),
    ) as Map).cast();

    test('are edited in the node file, the project left untouched', () async {
      final lib = library(Layout.classic());
      put(file, adopted);
      final date = DateTime(2025, 1, 2);
      project().setLastModifiedSync(date);
      final first = await scan(storage, lib);
      final bytes = project().readAsBytesSync();
      final owner = MemberId.generate();

      await setVersionLabel(storage, title, adoptedId, 'bridge');
      await setVersionOwner(storage, title, adoptedId, owner);

      expect(project().readAsBytesSync(), bytes);
      expect(project().lastModifiedSync(), date);
      expect(node()['versionLabels'], {adoptedId: 'bridge'});
      expect(node()['versionOwners'], {adoptedId: owner});
      // Unchanged project, changed node file: read again from the node.
      final second = await scan(storage, lib, previous: first);
      final m = second.titles.single.versions.single.metadata!;
      expect((m.id, m.label, m.owner), (adoptedId, 'bridge', owner));

      await setVersionOwner(storage, title, adoptedId, null);
      await setVersionLabel(storage, title, adoptedId, '');
      expect(node().keys, isNot(contains('versionOwners')));
      expect(node().keys, isNot(contains('versionLabels')));
      final third = await scan(storage, lib, previous: second);
      final cleared = third.titles.single.versions.single.metadata!;
      expect((cleared.label, cleared.owner), ('v1', null));
    });

    test('fall back to the folder name, without owner', () async {
      put(file, adopted);
      final m = (await scan(
        storage,
        library(Layout.classic()),
      )).titles.single.versions.single.metadata!;
      expect((m.id, m.label, m.owner), (adoptedId, 'v1', null));
      expect(node().keys, isNot(contains('versionLabels')));
    });

    test('ignore and keep OWNER and LABEL keys of a project', () async {
      final legacy = setExtState(unknown, VersionMetadata.section, {
        'VERSIONID': adoptedId,
        'OWNER': 'M',
        'LABEL': 'old label',
      });
      put(file, legacy);
      final lib = library(Layout.classic());
      await scan(storage, lib);

      await setVersionLabel(storage, title, adoptedId, 'new');
      final m = (await scan(
        storage,
        lib,
      )).titles.single.versions.single.metadata!;
      expect((m.id, m.label, m.owner), (adoptedId, 'new', null));
      expect(project().readAsStringSync(), legacy);

      final copy = await separateDuplicateVersion(
        storage,
        title,
        'Versions/v1/v1.rpp',
        label: 'new',
      );
      final values = RppProject.parse(project().readAsStringSync())
          .extState(VersionMetadata.section);
      expect(values, {'VERSIONID': copy, 'OWNER': 'M', 'LABEL': 'old label'});
    });

    test('require an existing node file', () {
      expect(
        setVersionLabel(storage, 'missing', adoptedId, 'x'),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('free tree scan', () {
    test('makes a title of every topmost folder holding a project', () async {
      put('band/2024/demo/demo.rpp', unknown);
      put('band/2024/demo/drums/v2/take.rpp', adopted);
      put('band/2024/demo/drums/notes.txt');
      put('band/2024/demo/Backups/demo-2024-01-02_1030.rpp', unknown);
      put('band/2024/demo/.trash/old.rpp', unknown);
      put('band/2024/demo/audio-files/a.wav');
      put('band/other/Song.RPP', unknown);
      final counting = CountingStorage(storage);

      final result = await scan(counting, library(null));

      expect(result.titles.map((t) => t.path), [
        'band/2024/demo',
        'band/other',
      ]);
      final demo = result.titles.first;
      expect(demo.levels, {
        'folder1': 'band',
        'folder2': '2024',
        'title': 'demo',
      });
      expect(demo.versions.map((v) => v.fileName), [
        'demo.rpp',
        'drums/v2/take.rpp',
      ]);
      expect(demo.versions.map((v) => v.key), [
        'demo.rpp',
        'drums/v2/take.rpp',
      ]);
      expect(demo.versions.every((v) => !v.isAdopted), isTrue);
      expect(result.freeTree, isTrue);
      expect(result.toAdopt, isEmpty);
      expect(issuePaths(result), isEmpty);
      expect(counting.reads.where(isProjectFile), isEmpty);
      expect(exists('band/2024/demo/.node.json'), isTrue);
      expect(exists('band/2024/demo/drums/v2/.node.json'), isFalse);
      expect(exists('band/.node.json'), isFalse);
      expect(result.nodes.keys, {'band/2024/demo', 'band/other'});
      expect(result.nodes['band/2024/demo']!.level, freeTreeLevel);
    });

    test('makes the root a single title when it holds a project', () async {
      put('top.rpp', unknown);
      put('band/demo/demo.rpp', unknown);

      final result = await scan(storage, library(null));

      expect(result.titles.single.path, '');
      expect(result.titles.single.versions.map((v) => v.fileName), [
        'band/demo/demo.rpp',
        'top.rpp',
      ]);
    });

    test('keys version statuses by relative path', () async {
      put('song/song.rpp', unknown);
      put('song/live/take.rpp', unknown);
      final lib = library(null);
      final first = await scan(storage, lib);
      final version = first.titles.single.versions.first;
      expect(version.fileName, 'live/take.rpp');

      await setVersionStatus(storage, 'song', version.key, 'done');
      final saved = jsonDecode(
        File(p.join(root.path, 'song', '.node.json')).readAsStringSync(),
      );
      expect(saved['versionStatuses'], {'live/take.rpp': 'done'});

      final title = (await scan(storage, lib, previous: first)).titles.single;
      expect(title.statusOf(title.versions.first), 'done');
      expect(title.statusOf(title.versions.last), isNull);
    });
  });

  group('project data', () {
    test('scan reads tempo, counts and plugins of layout versions', () async {
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      final result = await scan(storage, library(Layout.classic()));
      final v = result.titles.single.versions.single;
      expect(v.tempo, 128);
      expect(v.sampleRate, RppProject.parse(unknown).sampleRate);
      expect(v.sampleRate, isNotNull);
      expect((v.trackCount, v.itemCount), (13, 6));
      expect(v.length, greaterThan(0));
      expect(
        v.plugins.map((p) => p.identifier),
        containsAll(['reasynth.dll', 'reaeq.dll']),
      );
    });

    test('rescan reads again the files without their stamp', () async {
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      final lib = library(Layout.classic());
      final first = await scan(storage, lib);
      final path = p.joinAll([
        root.path,
        ...'band/album/song/Versions/v1/v1.rpp'.split('/'),
      ]);
      final date = File(path).lastModifiedSync();
      // Same size and date, other content: a migration rewrite.
      File(path)
        ..writeAsStringSync(unknown.replaceFirst('TEMPO 128', 'TEMPO 129'))
        ..setLastModifiedSync(date);

      final stale = await scan(storage, lib, previous: first);
      final fresh = await scan(
        storage,
        lib,
        previous: first.withoutStamps({'band/album/song/Versions/v1/v1.rpp'}),
      );

      expect(stale.titles.single.versions.single.tempo, 128);
      expect(fresh.titles.single.versions.single.tempo, 129);
    });

    test('duplicates share a version id across titles', () async {
      put('band/album/song/Versions/v1/v1.rpp', adopted);
      put('band/album/song/Versions/copy/copy.rpp', adopted);
      put('band/album/other/Versions/v1/v1.rpp', unknown);
      final result = await scan(storage, library(Layout.classic()));
      final duplicates = duplicateVersions(result.titles);
      expect(duplicates.values.single.map((d) => d.$2.fileName), [
        'Versions/copy/copy.rpp',
        'Versions/v1/v1.rpp',
      ]);
    });
  });

  group('scaffolding', () {
    bool dir(String path) =>
        Directory(p.joinAll([root.path, ...path.split('/')])).existsSync();

    /// A folder not organized yet: a title, a member subfolder in it, a
    /// member folder standing at the title depth, loose projects.
    MemoryStorage misorganized() => MemoryStorage()
      ..put('band/album/song/Versions/v1/v1.rpp', adopted)
      ..put('band/album/song/Alice/mix/a.rpp', unknown)
      ..put('band/single/Bob/take.rpp', unknown)
      ..put('band/loose.rpp', unknown)
      ..put('demo.rpp', unknown);

    test('scan creates no folder, only node files', () async {
      final memory = misorganized();
      final before = {...memory.dirs};

      final result = await scan(memory, library(Layout.classic()));

      expect(result.titles.map((t) => t.path), [
        'band/album/song',
        'band/single/Bob',
      ]);
      expect(memory.dirs, before);
      expect(memory.log, isNotEmpty);
      expect(memory.log.where((op) => !op.endsWith('/$nodeFileName')), isEmpty);
      expect(memory.log.every((op) => op.startsWith('write ')), isTrue);
    });

    test('scan without writeNodes writes nothing', () async {
      final memory = misorganized()
        ..put(
          'band/album/old/$nodeFileName',
          '{"nodeId":"${newUlid()}","level":"title"}',
        )
        ..put('band/album/old/v1.rpp', unknown);

      final result = await scan(
        memory,
        library(Layout.classic()),
        writeNodes: false,
      );

      expect(memory.log, isEmpty);
      expect(memory.changes, 0);
      // Only a folder whose node file and parents' node files exist.
      expect(result.titles, isEmpty);
      expect(result.corrupted, isEmpty);
    });

    test('free tree scan without writeNodes writes nothing', () async {
      final memory = MemoryStorage()
        ..put('songs/demo/v1.rpp', unknown)
        ..put(
          'songs/kept/$nodeFileName',
          '{"nodeId":"${newUlid()}","level":"$freeTreeLevel"}',
        )
        ..put('songs/kept/v1.rpp', unknown);

      final result = await scan(memory, library(null), writeNodes: false);

      expect(memory.changes, 0);
      expect(result.titles.map((t) => t.path), ['songs/kept']);
    });

    test('scan keeps the folders of titles and versions', () async {
      const folders = [
        'Assets',
        '.trash',
        'Versions/v1/Media',
        'Versions/v1/Renders',
      ];
      put('band/album/song/Versions/v1/v1.rpp', adopted);
      for (final name in folders) {
        Directory(p.joinAll([root.path, 'band', 'album', 'song', name]))
            .createSync(recursive: true);
      }

      await scan(storage, library(Layout.classic()));

      expect(folders.every((n) => dir('band/album/song/$n')), isTrue);
      expect(exists('band/album/song/.node.json'), isTrue);
    });

    test('free tree titles are not scaffolded', () async {
      put('songs/demo/v1.rpp', unknown);
      await scan(storage, library(null));
      expect(exists('songs/demo/.node.json'), isTrue);
      expect(dir('songs/demo/Media'), isFalse);
    });

    test('scaffoldTitle writes the node file only', () async {
      final node = await scaffoldTitle(storage, 'band/album/song', 'title');
      for (final name in ['Versions', 'Assets', '.trash', 'Media', 'Renders']) {
        expect(dir('band/album/song/$name'), isFalse, reason: name);
      }
      final saved = await readNodeFile(storage, 'band/album/song');
      expect((saved!.id, saved.level), (node.id, 'title'));
    });
  });

  group('history', () {
    const title = 'band/album/song';
    final when = DateTime(2026, 11, 7, 15, 30, 12);

    String read(String path) =>
        File(p.joinAll([root.path, ...path.split('/')])).readAsStringSync();

    test('backs up a version under its name and date', () async {
      const dir = '$title/Versions/Song - chorus';
      const file = 'Versions/Song - chorus/Song - chorus.RPP';
      put('$title/$file', adopted);

      final path = await backupVersion(storage, title, file, now: when);
      final again = await backupVersion(storage, title, file, now: when);

      expect(path, '$dir/.history/Song - chorus 2026-11-07 153012.RPP');
      expect(again, '$dir/.history/Song - chorus 2026-11-07 153012 (2).RPP');
      expect(read(path), rebaseProjectPaths(adopted, dir, '$dir/.history'));
      expect(read(path), isNot(adopted));
      expect(read('$title/$file'), adopted);
      final result = await scan(storage, library(Layout.classic()));
      expect(result.titles.single.versions, hasLength(1));
    });

    test('lists backups by version, newest first', () async {
      final id = VersionMetadata.fromExtState(
        RppProject.parse(adopted).extState(VersionMetadata.section),
      )!.id;
      put('$title/Versions/v1/v1.rpp', adopted);
      put('$title/Versions/v1/.history/unknown 2026-01-01 000000.rpp', unknown);
      put('$title/Versions/v1/.history/notes.txt', 'x');
      put('$title/Versions/v2/v2.rpp', adopted);
      await backupVersion(storage, title, 'Versions/v1/v1.rpp', now: when);
      await backupVersion(
        storage,
        title,
        'Versions/v1/v1.rpp',
        now: when.add(const Duration(days: 1)),
      );

      final history = await readHistory(storage, '$title/Versions/v1');

      expect(history.keys, [id]);
      expect(history[id]!.map((b) => b.created), [
        when.add(const Duration(days: 1)),
        when,
      ]);
      // Each version has its own history.
      expect(await readHistory(storage, '$title/Versions/v2'), isEmpty);
      expect(await readHistory(storage, title), isEmpty);
    });

    test('restores a backup after backing up the current state', () async {
      const dir = '$title/Versions/v1';
      put('$dir/v1.rpp', adopted);
      final backup = await backupVersion(
        storage,
        title,
        'Versions/v1/v1.rpp',
        now: when,
      );
      put('$dir/v1.rpp', '$adopted\n');

      final saved = await restoreBackup(
        storage,
        title,
        'Versions/v1/v1.rpp',
        backup,
        now: when.add(const Duration(hours: 1)),
      );

      const history = '$dir/.history';
      expect(read(backup), rebaseProjectPaths(adopted, dir, history));
      expect(
        read('$dir/v1.rpp'),
        rebaseProjectPaths(read(backup), history, dir),
      );
      expect(read(saved), rebaseProjectPaths('$adopted\n', dir, history));
    });

    const project = r'''<REAPER_PROJECT 0.1 "7.84/win64" 0
  RECORD_PATH "Media" ""
  RENDER_FILE ".\Renders"
  <TRACK
    <ITEM
      <SOURCE WAVE
        FILE "Media\kick.wav"
      >
    >
    <ITEM
      <SOURCE WAVE
        FILE "C:\Samples\snare.wav"
      >
    >
    <ITEM
      <SOURCE MIDI
        FILE "../../../../other.mid" QN
      >
    >
  >
>
''';

    RppProject parse(String text) => RppProject.parse(text);

    test('rebases relative paths into and out of the history', () {
      final backup = rebaseProjectPaths(project, title, '$title/.history');
      expect(parse(backup).mediaFiles, {
        r'..\Media\kick.wav',
        r'C:\Samples\snare.wav',
        '../../../../../other.mid',
      });
      expect(parse(backup).recordPath, r'..\Media');
      expect(parse(backup).renderFile, r'..\Renders');
      expect(backup, contains('FILE "../../../../../other.mid" QN'));

      final restored = rebaseProjectPaths(backup, '$title/.history', title);
      expect(parse(restored).mediaFiles, {
        r'Media\kick.wav',
        r'C:\Samples\snare.wav',
        '../../../../other.mid',
      });
      expect(parse(restored).recordPath, 'Media');
      expect(parse(restored).renderFile, 'Renders');
    });

    test('rebases an empty record path to the project folder', () {
      final text = project.replaceFirst(
        'RECORD_PATH "Media" ""',
        'RECORD_PATH "" ""',
      );
      final backup = rebaseProjectPaths(text, title, '$title/.history');
      expect(parse(backup).recordPath, '..');
      expect(
        parse(rebaseProjectPaths(backup, '$title/.history', title)).recordPath,
        '',
      );
    });

    test('normalizes paths lengthened by REAPER, keeps clean files', () async {
      final history = '$title/.history';
      final file = '$history/v1 2026-11-07 153012.rpp';
      final clean = rebaseProjectPaths(project, title, history);
      expect(rebaseProjectPaths(clean, history, history), clean);
      put(
        file,
        clean.replaceFirst(r'..\Media\kick.wav', r'..\Media\..\Media\kick.wav'),
      );

      await cleanBackupPaths(storage, file);

      expect(read(file), clean);
    });
  });

  group('versions', () {
    const title = 'band/album/song';

    test('suggests a name from title, label and owner', () {
      expect(suggestedVersionName('Song', 'chorus B'), 'Song - chorus B');
      expect(suggestedVersionName('Song', ' '), 'Song');
      expect(
        suggestedVersionName('Song', 'demo', owner: 'Bob'),
        'Song - demo - Bob',
      );
    });
    final owner = MemberId.generate();

    String read(String path) =>
        File(p.joinAll([root.path, ...path.split('/')])).readAsStringSync();

    VersionMetadata? metadataOf(String path) => VersionMetadata.fromExtState(
      RppProject.parse(read(path)).extState(VersionMetadata.section),
    );

    VersionMetadata meta([String label = 'x']) =>
        VersionMetadata(id: VersionId.generate(), owner: owner, label: label);

    /// Node file of the title, created if missing.
    Future<NodeFile> node() async =>
        await readNodeFile(storage, title) ??
        await scaffoldTitle(storage, title, 'title');

    String withoutMetadata(String text) => setExtState(
      text,
      VersionMetadata.section,
      {for (final k in meta().toExtState().keys) k: null},
    );

    bool dir(String path) =>
        Directory(p.joinAll([root.path, ...path.split('/')])).existsSync();

    test('creates a blank version, scanned as adopted', () async {
      await node();
      final m = meta('intro');
      final path = await createVersion(storage, title, 'Song - intro', m);

      expect(path, '$title/Versions/Song - intro/Song - intro.RPP');
      expect(dir('$title/Versions/Song - intro/Media'), isTrue);
      expect(dir('$title/Versions/Song - intro/Renders'), isTrue);
      final root = RppProject.parse(read(path)).document.root;
      expect(root.line('RECORD_PATH')!.params, ['Media', '']);
      expect(root.line('RENDER_FILE')!.params, ['Renders']);
      expect(RppProject.parse(read(path)).extState(VersionMetadata.section), {
        'VERSIONID': m.id,
      });
      final result = await scan(storage, library(Layout.classic()));
      final scanned = result.titles.single.versions.single;
      expect(scanned.folder, 'Song - intro');
      final read2 = scanned.metadata!;
      expect((read2.id, read2.label, read2.owner), (m.id, 'intro', owner));
    });

    test('version actions work on a title without its folders', () async {
      put('$title/Versions/v1/v1.rpp', adopted);
      await scan(storage, library(Layout.classic()));
      for (final name in [
        'Assets',
        '.trash',
        'Versions/v1/Media',
        'Versions/v1/.history',
      ]) {
        expect(dir('$title/$name'), isFalse, reason: name);
      }

      expect(await readHistory(storage, '$title/Versions/v1'), isEmpty);
      expect(await readTrash(storage, title), isEmpty);

      final created = await createVersion(storage, title, 'Song', meta());
      final backup = await backupVersion(storage, title, 'Versions/v1/v1.rpp');
      final trashed = await deleteVersion(storage, title, version('Song'));

      expect(exists(backup), isTrue);
      expect(
        (await readHistory(storage, '$title/Versions/v1')).values.single,
        hasLength(1),
      );
      expect(exists(created), isFalse);
      expect(trashed, '$title/.trash/Song');
      expect((await readTrash(storage, title)).map((e) => e.path), [trashed]);
    });

    test('writes no project when the node file is missing', () async {
      await expectLater(
        createVersion(storage, title, 'Song', meta()),
        throwsStateError,
      );
      expect(exists('$title/Versions/Song/Song.RPP'), isFalse);
    });

    test('writes no owner when none is given', () async {
      await node();
      final m = VersionMetadata(id: VersionId.generate(), label: 'solo');
      await createVersion(storage, title, 'Song', m);
      final saved = (await readNodeFile(storage, title))!;
      expect(saved.versionLabels, {m.id: 'solo'});
      expect(saved.versionOwners, isEmpty);
    });

    test('creates a version from a template, keeping its content', () async {
      await node();
      final path = await createVersion(
        storage,
        title,
        'Song',
        meta(),
        template: unknown,
      );

      final project = RppProject.parse(read(path));
      expect(project.tracks.length, RppProject.parse(unknown).tracks.length);
      expect(project.document.root.line('RECORD_PATH')!.params.first, 'Media');
    });

    test('refuses invalid or existing names', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      expect(
        () => createVersion(storage, title, 'Song', meta()),
        throwsStateError,
      );
      for (final name in [
        '',
        ' ',
        'a/b',
        '.hidden',
        'end.',
        // Kept by the application, in any case.
        'Assets',
        'versions',
        'media',
        'Renders',
        'BACKUPS',
        '.history',
        '.trash',
        'Media ',
      ]) {
        expect(isValidVersionName(name), isFalse, reason: name);
        expect(
          () => createVersion(storage, title, name, meta()),
          throwsArgumentError,
          reason: name,
        );
      }
      expect(isValidVersionName('Song - take 2'), isTrue);
    });

    test('duplicates a version folder under a new identity', () async {
      const from = '$title/Versions/Song';
      final date = DateTime(2025, 3, 4, 5, 6, 7);
      put('$from/Song.RPP', adopted);
      put('$from/Media/kick.wav', 'kick');
      File(p.joinAll([root.path, ...'$from/Media/kick.wav'.split('/')]))
          .setLastModifiedSync(date);
      put('$from/Renders/mix.wav', 'mix');
      put('$from/.history/Song 2026-01-01 000000.RPP', adopted);
      put('$from/notes.txt', 'x');
      await node();
      final m = meta('copy');

      final path = await duplicateVersion(
        storage,
        title,
        version('Song'),
        'Song - copy',
        m,
      );

      const to = '$title/Versions/Song - copy';
      expect(path, '$to/Song - copy.RPP');
      expect(metadataOf(path)!.id, m.id);
      expect(withoutMetadata(read(path)), withoutMetadata(adopted));
      expect(read('$to/Media/kick.wav'), 'kick');
      expect(
        File(p.joinAll([root.path, ...'$to/Media/kick.wav'.split('/')]))
            .lastModifiedSync(),
        date,
      );
      expect(dir('$to/Renders'), isTrue);
      expect(exists('$to/Renders/mix.wav'), isFalse);
      expect(dir('$to/.history'), isFalse);
      expect(exists('$to/notes.txt'), isFalse);
      expect(read('$from/Song.RPP'), adopted);
      final saved = (await readNodeFile(storage, title))!;
      expect(saved.versionLabels, {m.id: 'copy'});
      expect(saved.versionOwners, {m.id: owner});
    });

    test('duplicates a version without media', () async {
      put('$title/Versions/Song/Song.rpp', adopted);
      await node();

      final path = await duplicateVersion(
        storage,
        title,
        version('Song', 'Song.rpp'),
        'Song 2',
        meta(),
      );

      expect(path, '$title/Versions/Song 2/Song 2.rpp');
      expect(dir('$title/Versions/Song 2/Media'), isTrue);
    });

    test('separates a Save As copy, its label copied', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      put('$title/Versions/Song/Song copy.RPP', adopted);
      await node();
      await setVersionLabel(storage, title, adoptedId, 'chorus B');
      final other = MemberId.generate();
      await setVersionOwner(storage, title, adoptedId, other);

      final id = await separateDuplicateVersion(
        storage,
        title,
        'Versions/Song/Song copy.RPP',
        label: 'chorus B',
        owner: owner,
      );

      expect(id, isNot(adoptedId));
      expect(read('$title/Versions/Song/Song.RPP'), adopted);
      expect(metadataOf('$title/Versions/Song/Song copy.RPP')!.id, id);
      final saved = (await readNodeFile(storage, title))!;
      expect(saved.versionLabels, {adoptedId: 'chorus B', id: 'chorus B'});
      expect(saved.versionOwners, {adoptedId: other, id: owner});
      final versions = {
        for (final v in (await scan(
          storage,
          library(Layout.classic()),
        )).titles.single.versions)
          v.fileName: v.metadata!,
      };
      expect(versions['Versions/Song/Song copy.RPP']!.label, 'chorus B');
      expect(versions['Versions/Song/Song.RPP']!.owner, other);

      put('$title/Versions/Other/Other.RPP', unknown);
      await expectLater(
        separateDuplicateVersion(
          storage,
          title,
          'Versions/Other/Other.RPP',
          label: 'x',
        ),
        throwsStateError,
      );
    });

    test('separates a Save As copy, the fallback label kept', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      put('$title/Versions/Song/Song copy.RPP', adopted);
      await node();

      // The original has no entry: its label is its folder name.
      final id = await separateDuplicateVersion(
        storage,
        title,
        'Versions/Song/Song copy.RPP',
        label: 'Song',
      );

      final saved = (await readNodeFile(storage, title))!;
      expect(saved.versionLabels, {id: 'Song'});
      expect(saved.versionOwners, isEmpty);
      expect(metadataOf('$title/Versions/Song/Song copy.RPP')!.id, id);
    });

    test('renames a version folder and its project, edits its label', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      put('$title/Versions/Song/Media/a.wav', 'a');
      await node();
      final id = metadataOf('$title/Versions/Song/Song.RPP')!.id;

      final path = await renameVersion(
        storage,
        title,
        version('Song'),
        'Song B',
      );
      await setVersionLabel(storage, title, id, 'bridge');

      expect(path, '$title/Versions/Song B/Song B.RPP');
      expect(dir('$title/Versions/Song'), isFalse);
      expect(read('$title/Versions/Song B/Media/a.wav'), 'a');
      expect(metadataOf(path)!.id, id);
      final m = (await scan(
        storage,
        library(Layout.classic()),
      )).titles.single.versions.single.metadata!;
      expect((m.id, m.label), (id, 'bridge'));
      put('$title/Versions/Other/Other.RPP', unknown);
      expect(
        () => renameVersion(storage, title, version('Other'), 'Song B'),
        throwsStateError,
      );
      expect(
        () => renameVersion(storage, title, version('Other'), 'a/b'),
        throwsArgumentError,
      );
    });

    test('gives the project the name of its folder on a rename', () async {
      put('$title/Versions/Take/old name.rpp', adopted);

      final renamed = await renameVersion(
        storage,
        title,
        version('Take', 'old name.rpp'),
        'Take 2',
      );
      // Same folder name: only the project follows it.
      final same = await renameVersion(
        storage,
        title,
        version('Take 2', 'Take 2.rpp'),
        'Take 2',
      );
      put('$title/Versions/Mix/other.rpp', adopted);
      final file = await renameVersion(
        storage,
        title,
        version('Mix', 'other.rpp'),
        'Mix',
      );

      expect(renamed, '$title/Versions/Take 2/Take 2.rpp');
      expect(same, renamed);
      expect(file, '$title/Versions/Mix/Mix.rpp');
      expect(exists(file), isTrue);
      expect(
        () => renameVersion(
          storage,
          'free',
          Version(fileName: 'a/b.rpp', modified: DateTime(2026), size: 0),
          'c',
        ),
        throwsArgumentError,
      );
    });

    test(
      'moves version folders to the trash, free tree files beside',
      () async {
        put('$title/Versions/Song/Song.RPP', adopted);
        put('$title/Versions/Song/Media/a.wav', 'aa');
        put('$title/.trash/Song/Song.RPP', adopted);
        put('free/member/v2/take.rpp', unknown);

        final trashed = await deleteVersion(storage, title, version('Song'));
        final nested = await deleteVersion(
          storage,
          'free',
          Version(
            fileName: 'member/v2/take.rpp',
            modified: DateTime(2026),
            size: 0,
          ),
        );

        expect(trashed, '$title/.trash/Song (2)');
        expect(read('$trashed/Media/a.wav'), 'aa');
        expect(nested, 'free/member/v2/.trash/take.rpp');
        expect(dir('$title/Versions/Song'), isFalse);
        expect((await readTrash(storage, 'free')).map((e) => e.path), [nested]);
        final trash = {
          for (final e in await readTrash(storage, title)) e.path: e,
        };
        expect(trash.keys, unorderedEquals(['$title/.trash/Song', trashed]));
        expect(trash[trashed]!.isDirectory, isTrue);
        expect(trash[trashed]!.size, utf8.encode(adopted).length + 2);
      },
    );

    test('keeps only one version, the others to the trash', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      put('$title/Versions/B/B.rpp', unknown);
      put('$title/Versions/C/C.rpp', unknown);
      put('$title/.trash/B/B.rpp', unknown);
      put('$title/Assets/score.pdf', 'x');
      put('$title/notes/readme.txt', 'x');

      final trashed = await keepOnlyVersion(storage, title, [version('Song')]);

      expect(
        trashed,
        unorderedEquals(['$title/.trash/B (2)', '$title/.trash/C']),
      );
      expect(exists('$title/Versions/Song/Song.RPP'), isTrue);
      expect(exists('$title/Assets/score.pdf'), isTrue);
      expect(exists('$title/notes/readme.txt'), isTrue);
      expect(dir('$title/Versions/B'), isFalse);
      expect(exists('$title/.trash/C/C.rpp'), isTrue);
    });

    test('keeps several versions, the others to the trash', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      put('$title/Versions/B/B.rpp', unknown);
      put('$title/Versions/C/C.rpp', unknown);

      final trashed = await keepOnlyVersion(storage, title, [
        version('Song'),
        version('C', 'C.rpp'),
      ]);

      expect(trashed, ['$title/.trash/B']);
      expect(dir('$title/Versions/Song'), isTrue);
      expect(dir('$title/Versions/C'), isTrue);
      expect(dir('$title/Versions/B'), isFalse);
      await expectLater(
        keepOnlyVersion(storage, title, const []),
        throwsArgumentError,
      );
    });

    test('keeps a version only from its folder, alone in it', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      put('$title/Versions/Song/Song copy.RPP', adopted);
      put('$title/Versions/B/B.rpp', unknown);
      put('$title/Versions/Media/sub.rpp', unknown);

      // Its folder holds another project: nothing moves.
      await expectLater(
        keepOnlyVersion(storage, title, [version('Song')]),
        throwsA(isA<SharedVersionFolderException>()),
      );
      // Gone since the last scan: nothing moves.
      await expectLater(
        keepOnlyVersion(storage, title, [version('Gone')]),
        throwsStateError,
      );
      expect(dir('$title/Versions/B'), isTrue);

      await keepOnlyVersion(storage, title, [version('B', 'B.rpp')]);
      // A reserved folder is never a version.
      expect(exists('$title/Versions/Media/sub.rpp'), isTrue);
      expect(dir('$title/.trash/Song'), isTrue);
    });

    test('keeps a version whose folder changed case outside the app', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      put('$title/Versions/B/B.rpp', unknown);
      Directory(p.joinAll([root.path, ...title.split('/'), 'Versions', 'Song']))
          .renameSync(
            p.joinAll([root.path, ...title.split('/'), 'Versions', 'song']),
          );

      await keepOnlyVersion(storage, title, [version('Song')]);

      expect(exists('$title/Versions/song/Song.RPP'), isTrue);
      expect(dir('$title/Versions/B'), isFalse);
    }, testOn: 'windows || mac-os');

    test('refuses to move or rename a folder of several projects', () async {
      put('$title/Versions/Song/Song.RPP', adopted);
      put('$title/Versions/Song/Song copy.RPP', adopted);

      await expectLater(
        deleteVersion(storage, title, version('Song')),
        throwsA(isA<SharedVersionFolderException>()),
      );
      await expectLater(
        renameVersion(storage, title, version('Song'), 'Other'),
        throwsA(
          isA<SharedVersionFolderException>().having(
            (e) => e.folder,
            'folder',
            '$title/Versions/Song',
          ),
        ),
      );
      expect(exists('$title/Versions/Song/Song copy.RPP'), isTrue);
      expect(dir('$title/Versions/Other'), isFalse);
      expect(const SharedVersionFolderException('a').toString(), contains('a'));
    });

    test('renames a version by a change of case', () async {
      put('$title/Versions/mix/mix.rpp', adopted);

      final path = await renameVersion(
        storage,
        title,
        version('mix', 'mix.rpp'),
        'Mix',
      );

      expect(path, '$title/Versions/Mix/Mix.rpp');
      final names = [
        for (final e in Directory(
          p.joinAll([root.path, ...title.split('/'), 'Versions']),
        ).listSync())
          p.basename(e.path),
      ];
      expect(names, ['Mix']);
      expect(
        Directory(
          p.joinAll([root.path, ...title.split('/'), 'Versions', 'Mix']),
        ).listSync().map((e) => p.basename(e.path)),
        ['Mix.rpp'],
      );
    });

    test('purges trash entries only, folders whole', () async {
      put('$title/.trash/Song/Song.RPP', adopted);
      put('$title/.trash/Song/Media/a.wav', 'a');
      put('$title/.trash/score.pdf', 'x');
      put('$title/Versions/Song/Song.RPP', adopted);

      for (final path in [
        '$title/Versions/Song/Song.RPP',
        '$title/.trash/Song/Song.RPP',
      ]) {
        await expectLater(
          purgeTrash(storage, title, [path]),
          throwsArgumentError,
          reason: path,
        );
      }
      final trash = await readTrash(storage, title);
      expect(
        trash.map((e) => e.path),
        unorderedEquals(['$title/.trash/Song', '$title/.trash/score.pdf']),
      );
      await purgeTrash(storage, title, [for (final e in trash) e.path]);

      expect(dir('$title/.trash/Song'), isFalse);
      expect(exists('$title/.trash/score.pdf'), isFalse);
      expect(exists('$title/Versions/Song/Song.RPP'), isTrue);
      expect(await readTrash(storage, title), isEmpty);
    });
  });

  group('adoption', () {
    test('writes the id into the project, label and owner aside', () async {
      put('band/album/song/Versions/v1/v1.rpp', unknown);
      final lib = library(Layout.classic());
      expect((await scan(storage, lib)).toAdopt, hasLength(1));
      final metadata = VersionMetadata(
        id: VersionId.generate(),
        owner: MemberId.generate(),
        label: 'chorus B',
      );
      await adoptVersion(
        storage,
        'band/album/song',
        'Versions/v1/v1.rpp',
        metadata,
      );
      final result = await scan(storage, lib);
      final read = result.titles.single.versions.single.metadata!;
      expect(
        (read.id, read.owner, read.label),
        (metadata.id, metadata.owner, 'chorus B'),
      );
      expect(result.toAdopt, isEmpty);
      final text = File(
        p.joinAll([
          root.path,
          'band',
          'album',
          'song',
          'Versions',
          'v1',
          'v1.rpp',
        ]),
      ).readAsStringSync();
      expect(RppProject.parse(text).extState(VersionMetadata.section), {
        'VERSIONID': metadata.id,
      });
    });

    test('leaves the project intact when its write fails', () async {
      final memory = MemoryStorage()
        ..put('song/v1.rpp', unknown)
        ..put('song/.node.json', '{"nodeId":"${newUlid()}","level":"title"}');
      final metadata = VersionMetadata(id: VersionId.generate(), label: 'a');
      // Change 1: the node file; change 2: the project.
      memory.failAt = 2;

      await expectLater(
        adoptVersion(memory, 'song', 'v1.rpp', metadata),
        throwsA(isA<InjectedFailure>()),
      );

      expect(memory.text('song/v1.rpp'), unknown);
      // The entry left behind names no version: harmless, and the adoption
      // can simply start again under a new id.
      memory.failAt = null;
      final retry = VersionMetadata(id: VersionId.generate(), label: 'b');
      await adoptVersion(memory, 'song', 'v1.rpp', retry);
      final node = (await readNodeFile(memory, 'song'))!;
      expect(node.versionLabels, {metadata.id: 'a', retry.id: 'b'});
      expect(
        VersionMetadata.fromExtState(
          RppProject.parse(memory.text('song/v1.rpp'))
              .extState(VersionMetadata.section),
        )!.id,
        retry.id,
      );
    });

    test('accepts portable folder names only', () {
      expect(isValidFolderName('Album 2'), isTrue);
      expect(isValidFolderName(Layout.unassigned), isTrue);
      for (final name in ['', '.hidden', 'a/b', r'a\b', 'a:b', 'end.', 'x ']) {
        expect(isValidFolderName(name), isFalse, reason: name);
      }
    });
  });

  group('known values', () {
    test('are pre-filled from the folders of the titles', () async {
      put('band/album/song/v1.rpp', unknown);
      put('band/album/song/Media/x.rpp', unknown);
      put('band/_Unassigned/other/v1.rpp', unknown);
      put('solo/live/song/member/x.rpp', unknown);
      put('loose/a.rpp', unknown);
      put('a/Media/b/x.rpp', unknown);
      put('a/b/c/Backups/x.rpp', unknown);
      put('.collab/m/a/b/x.rpp', unknown);

      expect(await prefillKnownValues(storage, Layout.classic()), const [
        KnownValue('band', [
          KnownValue(Layout.unassigned),
          KnownValue('album'),
        ]),
        KnownValue('solo', [KnownValue('live')]),
      ]);
      expect(
        await prefillKnownValuesIn(root.path, Layout.projectOriented()),
        const [KnownValue('band'), KnownValue('solo')],
      );
      expect(
        await prefillKnownValues(storage, Layout([const LayoutLevel('t')])),
        isEmpty,
      );
    });

    test('recognize misplaced levels with their target', () async {
      final lib = library(Layout.classic()).withKnownValues(const [
        KnownValue('Band', [
          KnownValue('First album'),
          KnownValue(Layout.unassigned),
        ]),
      ]);
      put('Band/First album/Song/Versions/v/v.rpp', unknown);
      put('Band/_Unassigned/Other/Versions/v/v.rpp', unknown);
      put('First album/Song2/Versions/v/v.rpp', unknown);
      put('Loose/Versions/v/v.rpp', unknown);
      put('Band/Loose2/Versions/v/v.rpp', unknown);
      put('Stranger/Album/Song/Versions/v/v.rpp', unknown);

      final result = await scan(storage, lib);

      // Titles placed too high stay visible, tagged as at their target.
      expect(result.titles.map((t) => t.path), [
        'Band/First album/Song',
        'Band/Loose2',
        'Band/_Unassigned/Other',
        'Loose',
      ]);
      expect(result.titles.last.levels, {
        'artist': Layout.unassigned,
        'album': Layout.unassigned,
        'title': 'Loose',
      });
      expect(result.titles.last.versions.single.fileName, 'Versions/v/v.rpp');
      expect(result.titles[1].levels['artist'], 'Band');
      expect(layoutIssues(result), {
        ReportKind.misplacedLevel: [
          const ReportItem.misplaced(
            'First album',
            level: LayoutLevel('album'),
            target: 'Band/First album',
          ),
        ],
        ReportKind.titleTooHigh: [
          const ReportItem.misplaced(
            'Band/Loose2',
            level: LayoutLevel('title'),
            target: 'Band/_Unassigned/Loose2',
          ),
          const ReportItem.misplaced(
            'Loose',
            level: LayoutLevel('title'),
            target: '_Unassigned/_Unassigned/Loose',
          ),
        ],
        ReportKind.unknownValue: [
          const ReportItem.misplaced('Stranger', level: LayoutLevel('artist')),
        ],
      });
      expect(result.candidates.map((c) => c.root), [
        'Band/First album/Song',
        'Band/Loose2',
        'Band/_Unassigned/Other',
        'First album/Song2',
        'Loose',
        'Stranger/Album/Song',
      ]);
      expect(exists('Stranger/$nodeFileName'), isFalse);
      expect(exists('Stranger/Album/Song/$nodeFileName'), isFalse);

      // Without known values, levels are recognized by depth only.
      final byDepth = await scan(storage, library(Layout.classic()));
      expect(
        byDepth.issues.items.keys,
        isNot(contains(ReportKind.unknownValue)),
      );
      expect(
        byDepth.issues.items.keys,
        isNot(contains(ReportKind.titleTooHigh)),
      );
      expect(
        byDepth.titles.map((t) => t.path),
        contains('Stranger/Album/Song'),
      );
    });

    test('keep a title placed too high hidden if its node is another '
        'level', () async {
      final lib = library(Layout.projectOriented())
          .withKnownValues(const [KnownValue('Band')]);
      put('Band/Song/Versions/v/v.rpp', unknown);
      put('Old/Versions/v/v.rpp', unknown);
      put('Old/$nodeFileName', '{"nodeId":"N","level":"artist"}');

      final result = await scan(storage, lib);
      expect(result.titles.map((t) => t.path), ['Band/Song']);
      expect(result.issues.items[ReportKind.titleTooHigh], [
        const ReportItem.misplaced(
          'Old',
          level: LayoutLevel('title'),
          target: '_Unassigned/Old',
        ),
      ]);
    });
  });
}
