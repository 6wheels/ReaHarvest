import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;
import 'package:test/test.dart';

const fixtures = '../../test/fixtures';

/// Storage recording the paths read.
final class CountingStorage implements RepositoryStorage {
  CountingStorage(this.inner);

  final RepositoryStorage inner;
  final reads = <String>[];

  @override
  Future<List<StorageEntry>> list(String dir, {bool recursive = false}) {
    listed.add(recursive ? '$dir/**' : dir);
    return inner.list(dir, recursive: recursive);
  }

  @override
  Future<StorageEntry?> stat(String path) => inner.stat(path);

  /// Folders listed, recursive ones suffixed with `/**`.
  final listed = <String>[];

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
  final owner = MemberId.generate();
  final t0 = DateTime(2026, 1, 2, 3, 4, 5, 6, 7);
  final t1 = DateTime(2026, 2, 1);

  Library library() => Library(
    id: LibraryId.generate(),
    mode: LibraryMode.local,
    layout: Layout.classic(),
  );

  Title title(
    LibraryId lib,
    String artist,
    String album,
    String name, {
    List<Version> versions = const [],
    List<String> tags = const [],
    int trashSize = 0,
    int trashedVersions = 0,
    int backupCount = 0,
  }) => Title(
    id: NodeId.generate(),
    libraryId: lib,
    path: '$artist/$album/$name',
    levels: {'artist': artist, 'album': album, 'title': name},
    tags: tags,
    versions: versions,
    trashSize: trashSize,
    trashedVersions: trashedVersions,
    backupCount: backupCount,
  );

  Version version(String fileName, {String? label, MemberId? by}) => Version(
    fileName: fileName,
    modified: t0,
    size: 10,
    folder: label == null ? null : 'take',
    sizes: label == null
        ? const {}
        : const {SizeCategory.project: 6, SizeCategory.history: 4},
    sampleRate: label == null ? null : 48000,
    tempo: label == null ? null : 98.5,
    length: label == null ? null : 184.5,
    trackCount: label == null ? null : 12,
    itemCount: label == null ? null : 40,
    plugins: [
      if (label != null)
        const PluginRef(
          kind: 'VST3',
          name: 'Comp (Vendor)',
          identifier: 'comp.vst3',
        ),
    ],
    media: [if (label != null) r'Media\kick.wav'],
    recordPath: label == null ? null : 'Media',
    renderFile: label == null ? null : 'Renders',
    namedFiles: [if (label != null) 'hall.wav'],
    metadata: label == null
        ? null
        : VersionMetadata(
            id: VersionId.generate(),
            owner: by ?? owner,
            label: label,
          ),
  );

  late LocalIndex index;

  setUp(() => index = LocalIndex.inMemory());
  tearDown(() => index.close());

  group('LocalIndex', () {
    test('lists the files below a folder', () {
      final lib = library();
      index.update(
        lib,
        ScanResult(
          stamps: {
            'a/x.rpp': (size: 1, modified: t0),
            'a/b/y.wav': (size: 2, modified: t0),
            'ab/z.wav': (size: 3, modified: t0),
          },
        ),
      );
      expect(index.files(lib.id, below: 'a').map((f) => f.path), [
        'a/b/y.wav',
        'a/x.rpp',
      ]);
      expect(index.files(lib.id, below: '').length, 3);
    });

    test('stores and restores libraries, titles, versions and issues', () {
      final lib = library();
      final song = title(
        lib.id,
        'Band',
        'First Album',
        'Song',
        versions: [
          version('a.RPP', label: 'chorus B'),
          version('b.rpp'),
        ],
        trashSize: 500,
        trashedVersions: 2,
        backupCount: 3,
      );
      final nodeId = NodeId.generate();
      index.update(
        lib,
        ScanResult(
          titles: [song],
          nodes: {'Band': NodeFile(nodeId, 'artist')},
          issues: Report({
            ReportKind.knownVersionElsewhere: [
              const ReportItem.misplaced(
                'Band/First Album/Song/mix/x.rpp',
                level: LayoutLevel('title'),
                target: 'Band/First Album/Other',
              ),
            ],
            ReportKind.projectTooShallow: [
              const ReportItem.misplaced(
                'loose.rpp',
                level: LayoutLevel('gone'),
              ),
            ],
            ReportKind.duplicateVersionId: [
              const ReportItem('Band/First Album/Song/b.rpp', 'id1'),
              const ReportItem('Band/First Album/Song/a.RPP', 'id1'),
            ],
          }),
          corrupted: ['Band/bad.rpp'],
          orphanNodes: ['Band/render/.node.json'],
          stamps: {'Band/First Album/Song/a.RPP': (size: 10, modified: t0)},
        ),
      );

      expect(index.libraries().single.id, lib.id);
      final restored = index.scanResult(lib.id)!;
      final t = restored.titles.single;
      expect(t.id, song.id);
      expect(t.levels, song.levels);
      expect((t.trashSize, t.trashedVersions, t.backupCount), (500, 2, 3));
      expect(t.levels.keys, ['artist', 'album', 'title']);
      expect(t.versions.map((v) => v.fileName), ['a.RPP', 'b.rpp']);
      final a = t.versions.first;
      expect(a.metadata!.id, song.versions.first.metadata!.id);
      expect(a.metadata!.owner, owner);
      expect(a.metadata!.label, 'chorus B');
      expect(a.modified, t0);
      expect((a.folder, a.size, a.sampleRate), ('take', 10, 48000));
      expect(a.sizes, {SizeCategory.project: 6, SizeCategory.history: 4});
      expect(t.versions.last.sizes, isEmpty);
      expect(a.tempo, 98.5);
      expect((a.length, a.trackCount, a.itemCount), (184.5, 12, 40));
      expect(a.plugins, song.versions.first.plugins);
      expect(a.media, [r'Media\kick.wav']);
      expect((a.recordPath, a.renderFile), ('Media', 'Renders'));
      expect(a.namedFiles, ['hall.wav']);
      expect(t.versions.last.namedFiles, isEmpty);
      expect(t.versions.last.isAdopted, isFalse);
      expect(
        (t.versions.last.folder, t.versions.last.sampleRate),
        (null, null),
      );
      expect(t.versions.last.tempo, isNull);
      expect(t.versions.last.trackCount, isNull);
      expect(t.versions.last.plugins, isEmpty);
      expect(t.versions.last.media, isEmpty);
      expect(t.versions.last.recordPath, isNull);
      expect(restored.nodes['Band']!.id, nodeId);
      expect(restored.issues.items, {
        ReportKind.knownVersionElsewhere: [
          const ReportItem.misplaced(
            'Band/First Album/Song/mix/x.rpp',
            level: LayoutLevel('title'),
            target: 'Band/First Album/Other',
          ),
        ],
        ReportKind.projectTooShallow: [
          const ReportItem.misplaced('loose.rpp', level: LayoutLevel('gone')),
        ],
        ReportKind.duplicateVersionId: [
          const ReportItem('Band/First Album/Song/a.RPP', 'id1'),
          const ReportItem('Band/First Album/Song/b.rpp', 'id1'),
        ],
      });
      expect(restored.corrupted, ['Band/bad.rpp']);
      expect(restored.orphanNodes, ['Band/render/.node.json']);
      expect(index.issues(kind: ReportKind.orphanNode), [
        (
          library: lib.id,
          source: RootKind.workspace,
          kind: ReportKind.orphanNode,
          item: const ReportItem('Band/render/.node.json'),
        ),
      ]);
      // Sorted by kind (display order), then path.
      final all = index.issues();
      expect(all.map((i) => i.kind), [
        ReportKind.corrupted,
        ReportKind.projectTooShallow,
        ReportKind.knownVersionElsewhere,
        ReportKind.duplicateVersionId,
        ReportKind.duplicateVersionId,
        ReportKind.orphanNode,
      ]);
      expect(
        [for (final i in all) i.item.level?.key],
        [null, 'gone', 'title', null, null, null],
      );
      // By path, and by title candidate, in one root.
      final deep = all.firstWhere(
        (i) => i.kind == ReportKind.knownVersionElsewhere,
      );
      expect(index.issuesAt(lib.id, RootKind.workspace, deep.item.path), [
        deep,
      ]);
      expect(
        index.issuesAt(lib.id, RootKind.repository, deep.item.path),
        isEmpty,
      );
      final other = library();
      index.update(
        other,
        ScanResult(corrupted: ['a.rpp'], orphanNodes: ['b/.node.json']),
        source: RootKind.repository,
      );
      expect(
        {for (final i in index.issues(library: other.id)) i.source},
        {RootKind.repository},
      );
      final libraries = [for (final i in index.issues()) i.library];
      expect(libraries, [...libraries]..sort());
      expect(libraries.toSet(), {lib.id, other.id});
      expect(index.issues(library: other.id), hasLength(2));
      index.removeLibrary(other.id);
      expect(restored.stamps, {
        'Band/First Album/Song/a.RPP': (size: 10, modified: t0),
      });
      expect(restored.toAdopt.single.$2.fileName, 'b.rpp');
      expect(restored.freeTree, isFalse);

      expect(index.scanResult(LibraryId.generate()), isNull);
      index.removeLibrary(lib.id);
      expect(index.libraries(), isEmpty);
      expect(index.titles(), isEmpty);
      expect(index.files(lib.id), isEmpty);
    });

    test('keeps hashes of unchanged files only', () async {
      final lib = library();
      ScanResult scanOf(Map<String, FileStamp> stamps) =>
          ScanResult(stamps: stamps);

      index.update(
        lib,
        scanOf({
          'a.wav': (size: 1, modified: t0),
          'b.wav': (size: 2, modified: t0),
          'c.wav': (size: 3, modified: t0),
        }),
      );
      final hashed = <String>[];
      final count = await index.hashPending(lib.id, (path) async {
        hashed.add(path);
        return 'h-$path';
      });
      expect(count, 3);
      expect(hashed, ['a.wav', 'b.wav', 'c.wav']);
      expect(index.hashOf(lib.id, 'a.wav'), 'h-a.wav');

      index.update(
        lib,
        scanOf({
          'a.wav': (size: 1, modified: t0),
          'b.wav': (size: 2, modified: t1),
          'd.wav': (size: 4, modified: t0),
        }),
      );
      expect(index.hashOf(lib.id, 'a.wav'), 'h-a.wav');
      expect(index.hashOf(lib.id, 'b.wav'), isNull);
      expect(index.files(lib.id).map((f) => f.path), [
        'a.wav',
        'b.wav',
        'd.wav',
      ]);
      expect(index.files(lib.id, unhashedOnly: true).map((f) => f.path), [
        'b.wav',
        'd.wav',
      ]);

      // A hash computed for an outdated stamp is not stored.
      expect(
        index.setHash(lib.id, 'b.wav', (size: 2, modified: t0), 'stale'),
        isFalse,
      );
      expect(index.hashOf(lib.id, 'b.wav'), isNull);
    });

    test('lists titles of all libraries', () {
      final one = library();
      final two = library();
      index.update(one, ScanResult(titles: [title(one.id, 'A', 'B', 'C')]));
      index.update(
        two,
        ScanResult(
          titles: [title(two.id, 'X', 'Y', 'Z'), title(two.id, 'D', 'E', 'F')],
        ),
      );
      expect(index.titles().length, 3);
      expect(index.titles(library: two.id).map((t) => t.path), [
        'D/E/F',
        'X/Y/Z',
      ]);

      index.update(two, const ScanResult());
      expect(index.titles().single.path, 'A/B/C');
    });

    test('stores the journal position of the last scan', () {
      final lib = library();
      expect(index.journalPosition(lib.id), isNull);
      const position = (folder: '.migration/2026-11-12_000000_000', line: 7);
      index.update(lib, const ScanResult(journalPosition: position));
      expect(index.journalPosition(lib.id), position);
      expect(index.scanResult(lib.id)!.journalPosition, position);
      index.update(lib, const ScanResult());
      expect(index.journalPosition(lib.id), isNull);
    });

    test('persists to disk and survives a reopen', () {
      final dir = Directory.systemTemp.createTempSync('reaharvest_index_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = p.join(dir.path, 'index.db');
      final lib = library();
      final disk = LocalIndex.open(path);
      disk.update(lib, ScanResult(titles: [title(lib.id, 'A', 'B', 'C')]));
      disk.close();
      final reopened = LocalIndex.open(path);
      addTearDown(reopened.close);
      expect(reopened.titles().single.path, 'A/B/C');
    });

    test('serves 1,000 titles in under a second', () {
      final lib = library();
      index.update(
        lib,
        ScanResult(
          titles: [
            for (var i = 0; i < 1000; i++)
              title(
                lib.id,
                'Artist ${i % 20}',
                'Album ${i % 100}',
                'Title $i',
                versions: [
                  for (var v = 0; v < 5; v++)
                    version('v$v.rpp', label: 'take $v'),
                ],
              ),
          ],
        ),
      );
      final watch = Stopwatch()..start();
      final titles = index.titles();
      final search = TitleSearch(titles);
      search.search('titl 99');
      watch.stop();
      expect(titles.length, 1000);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('stores and restores title candidates', () async {
      final root = Directory.systemTemp.createTempSync('reaharvest_scan_');
      addTearDown(() => root.deleteSync(recursive: true));
      final lib = library().withKnownValues(const [
        KnownValue('Band', [KnownValue('Album')]),
      ]);
      final project = File('$fixtures/tracks.rpp').readAsStringSync();
      for (final path in [
        'Band/Album/Song/Versions/v1/v1.rpp',
        'Band/Album/Song/loose.rpp',
        'Band/Album/x.rpp',
        'Stranger/Album/One/Versions/v/v.rpp',
        'Stranger/Album/Two/Versions/v/v.rpp',
      ]) {
        File(p.joinAll([root.path, ...path.split('/')]))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(project);
      }
      final storage = CountingStorage(MountedFolderStorage(root.path));
      final result = await scan(storage, lib);
      index.update(lib, result);

      final restored = index.scanResult(lib.id)!;
      Object? describe(ScanResult s) => [
        for (final c in s.candidates)
          [
            c.root,
            c.title,
            for (final v in c.versions) [v.fileName, v.tempo],
            c.issues.toString(),
          ],
      ];
      expect(describe(restored), describe(result));
      expect(restored.candidates.map((c) => c.root), [
        'Band/Album',
        'Band/Album/Song',
        'Stranger/Album/One',
        'Stranger/Album/Two',
      ]);
      // A project of a candidate is not a version of its title.
      expect(index.titles().single.versions.map((v) => v.fileName), [
        'Versions/v1/v1.rpp',
      ]);
      // An unknown folder above two candidates: one row each, shown once.
      expect(
        index.issues(kind: ReportKind.unknownValue).map((i) => i.item.path),
        ['Stranger'],
      );
      expect(restored.issues.items[ReportKind.unknownValue], hasLength(1));
      // By candidate, in the root it was found in.
      final song = restored.candidates.firstWhere(
        (c) => c.root == 'Band/Album/Song',
      );
      expect(
        index
            .issuesOfCandidate(lib.id, RootKind.workspace, song.root)
            .map((i) => i.kind),
        song.issues.sections.map((s) => s.$1),
      );
      expect(
        index.issuesOfCandidate(lib.id, RootKind.repository, song.root),
        isEmpty,
      );

      storage.reads.clear();
      await scan(storage, lib, previous: restored);
      expect(storage.reads, isEmpty);
    });

    test('restored scan makes a rescan incremental', () async {
      final root = Directory.systemTemp.createTempSync('reaharvest_scan_');
      addTearDown(() => root.deleteSync(recursive: true));
      final song = Directory(
        p.join(root.path, 'Band', 'Album', 'Song', 'Versions', 'v1'),
      )..createSync(recursive: true);
      File('$fixtures/tracks.rpp').copySync(p.join(song.path, 'v1.rpp'));
      File(p.join(song.path, 'Media', 'kick.wav'))
        ..createSync(recursive: true)
        ..writeAsStringSync('audio');

      final lib = library();
      final storage = CountingStorage(MountedFolderStorage(root.path));
      index.update(lib, await scan(storage, lib));
      expect(
        index.files(lib.id).map((f) => f.path),
        containsAll([
          'Band/Album/Song/Versions/v1/v1.rpp',
          'Band/Album/Song/Versions/v1/Media/kick.wav',
          'Band/Album/Song/.node.json',
        ]),
      );

      // After a restart: the stored scan is the baseline.
      storage.reads.clear();
      final again = await scan(
        storage,
        lib,
        previous: index.scanResult(lib.id),
      );
      expect(storage.reads, isEmpty);
      expect(
        again.titles.single.versions.single.fileName,
        'Versions/v1/v1.rpp',
      );
      expect(
        again.titles.single.versions.single.size,
        File('$fixtures/tracks.rpp').lengthSync() + 'audio'.length,
      );
    });

    test('stores statuses and keeps them across a restart', () async {
      final root = Directory.systemTemp.createTempSync('reaharvest_scan_');
      addTearDown(() => root.deleteSync(recursive: true));
      Directory(p.join(root.path, 'Band', 'Album', 'Song', 'Versions', 'v1'))
          .createSync(recursive: true);
      File('$fixtures/tracks.rpp').copySync(
        p.join(root.path, 'Band', 'Album', 'Song', 'Versions', 'v1', 'v1.rpp'),
      );
      final lib = library();
      final storage = MountedFolderStorage(root.path);
      final versionId = (await scan(
        storage,
        lib,
      )).titles.single.versions.single.key;
      await setVersionStatus(storage, 'Band/Album/Song', versionId, 'done');
      index.update(lib, await scan(storage, lib));

      final stored = index.titles().single;
      // The title status is derived from the version statuses.
      expect(stored.status, 'done');
      expect(stored.versionStatuses, {versionId: 'done'});

      // After a restart, unchanged node files are not read again: statuses
      // must come from the stored scan.
      final again = await scan(
        storage,
        lib,
        previous: index.scanResult(lib.id),
      );
      expect(again.titles.single.status, 'done');
      expect(again.nodes['Band/Album/Song']!.versionStatuses, {
        versionId: 'done',
      });
    });

    test('keeps version labels and owners across a restart', () async {
      final root = Directory.systemTemp.createTempSync('reaharvest_scan_');
      addTearDown(() => root.deleteSync(recursive: true));
      const title = 'Band/Album/Song';
      final lib = library();
      final storage = MountedFolderStorage(root.path);
      await scaffoldTitle(storage, title, 'title');
      final kept = VersionMetadata(
        id: VersionId.generate(),
        label: 'chorus B',
        owner: owner,
      );
      await createVersion(storage, title, 'v1', kept);
      final gone = VersionId.generate();
      await setVersionLabel(storage, title, gone, 'old take');
      index.update(lib, await scan(storage, lib));

      final stored = index.titles().single.versions.single.metadata!;
      expect((stored.label, stored.owner), ('chorus B', owner));

      // Unchanged node file: not read again, its entries come from the
      // stored scan, those of versions that no longer exist included.
      final again = await scan(
        storage,
        lib,
        previous: index.scanResult(lib.id),
      );
      final m = again.titles.single.versions.single.metadata!;
      expect((m.id, m.label, m.owner), (kept.id, 'chorus B', owner));
      expect(again.nodes[title]!.versionLabels, {
        kept.id: 'chorus B',
        gone: 'old take',
      });
      expect(again.nodes[title]!.versionOwners, {kept.id: owner});
    });
  });

  group('updateTitle', () {
    /// Comparable form of the scan stored in [index] for [id].
    Object describe(LocalIndex index, LibraryId id) {
      final s = index.scanResult(id)!;
      return {
        'titles': [
          for (final t in s.titles)
            [
              t.id,
              t.path,
              t.levels,
              t.status,
              t.versionStatuses,
              for (final v in t.versions)
                [
                  v.fileName,
                  v.folder,
                  v.size,
                  v.sampleRate,
                  v.modified,
                  v.metadata?.id,
                  v.metadata?.label,
                  v.metadata?.owner,
                  v.tempo,
                  v.trackCount,
                  v.media,
                  v.recordPath,
                  v.renderFile,
                ],
            ],
        ],
        'nodes': {
          for (final MapEntry(:key, :value) in s.nodes.entries)
            key: [
              value.id,
              value.level,
              value.versionStatuses,
              value.versionLabels,
              value.versionOwners,
            ],
        },
        'issues': [
          for (final i in index.issues(library: id))
            [i.kind, i.item.path, i.item.detail, i.item.level?.key],
        ],
        'candidates': [
          for (final c in s.candidates)
            [
              c.root,
              c.title,
              for (final v in c.versions) [v.fileName, v.metadata?.id],
              c.issues.toString(),
            ],
        ],
        'stamps': s.stamps,
      };
    }

    String project({VersionId? id, List<String> media = const []}) => [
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
      if (id != null) ...[
        '  <EXTSTATE',
        '    <${VersionMetadata.section}',
        '      ${VersionMetadata.idKey} $id',
        '    >',
        '  >',
      ],
      '>',
    ].join('\n');

    late Directory root;
    late CountingStorage storage;

    void put(String path, String content) =>
        File(p.joinAll([root.path, ...path.split('/')]))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(content);

    setUp(() {
      root = Directory.systemTemp.createTempSync('reaharvest_title_');
      storage = CountingStorage(MountedFolderStorage(root.path));
    });
    tearDown(() => root.deleteSync(recursive: true));

    /// Indexes [lib] with a full scan, then scans the title [path] only,
    /// stores it, and checks the index against a full scan in another one.
    Future<void> rescanAndCompare(Library lib, String path) async {
      final stored = index.scanResult(lib.id)!;
      // Only the stored rows of the title are loaded for its rescan.
      final slice = index.storedTitle(lib.id, path)!;
      expect(slice.titles.map((t) => t.path), [path]);
      expect(slice.nodes.keys, [path]);
      expect(slice.stamps.keys.every((k) => k.startsWith('$path/')), isTrue);
      final previous = slice.titles.single;
      storage
        ..listed.clear()
        ..reads.clear();
      final result = await scanTitle(storage, lib, previous, stored: slice);
      expect(storage.listed, ['$path/**']);
      expect(storage.reads, isNot(contains('$path/.node.json')));
      index.updateTitle(lib, path, result);

      final full = LocalIndex.inMemory();
      addTearDown(full.close);
      full.update(lib, await scan(storage, lib, previous: stored));
      expect(describe(index, lib.id), describe(full, lib.id));
    }

    test('rescans one title of 1,000 as a full scan would', () async {
      final lib = library();
      final shared = VersionId.generate();
      for (var i = 0; i < 1000; i++) {
        put(
          'Artist ${i % 10}/Album ${i % 50}/Title $i/Versions/v/v.rpp',
          project(id: i < 2 ? shared : VersionId.generate()),
        );
      }
      index.update(lib, await scan(storage, lib));
      expect(
        index
            .issues(kind: ReportKind.duplicateVersionId)
            .map((i) => i.item.path),
        [
          'Artist 0/Album 0/Title 0/Versions/v/v.rpp',
          'Artist 1/Album 1/Title 1/Versions/v/v.rpp',
        ],
      );
      const one = 'Artist 1/Album 1/Title 1';

      // Separated: the duplicate across titles is gone.
      put('$one/Versions/v/v.rpp', project(id: VersionId.generate()));
      put('$one/Versions/v/Media/a.wav', 'a');
      put('$one/Versions/v/mix/deep.rpp', project());
      put('$one/loose.rpp', project());
      await rescanAndCompare(lib, one);
      expect(index.issues(kind: ReportKind.duplicateVersionId), isEmpty);
      expect(
        index
            .issues(kind: ReportKind.projectInTitleFolder)
            .map((i) => i.item.path),
        unorderedEquals(['$one/Versions/v/mix/deep.rpp', '$one/loose.rpp']),
      );

      // A copy keeping the id of another title: found again.
      final copyId = index
          .titles(library: lib.id)
          .first
          .versions
          .single
          .metadata!
          .id;
      put('$one/Versions/copy/copy.rpp', project(id: copyId));
      await rescanAndCompare(lib, one);
      expect(index.issues(kind: ReportKind.duplicateVersionId), hasLength(2));

      // A copy of that version folder is a copy, not a duplicate.
      put('$one/Versions/copy (1)/copy.rpp', project(id: copyId));
      await rescanAndCompare(lib, one);
      expect(index.issues(kind: ReportKind.duplicateVersionId), hasLength(2));
      expect(
        index.issues(kind: ReportKind.projectCopy).single.item.path,
        '$one/Versions/copy (1)',
      );
    });

    test('keeps hashes of unchanged files and the level issues', () async {
      final lib = library().withKnownValues(const [
        KnownValue('Band', [KnownValue('Album'), KnownValue('Album 2')]),
      ]);
      const song = 'Band/Album/Song';
      put('$song/Versions/v/v.rpp', project(media: [r'Media\a.wav']));
      put('$song/Versions/v/Media/a.wav', 'a');
      put('$song/Versions/v/Media/b.wav', 'b');
      put('Band/Loose/Versions/v/v.rpp', project());
      put('Band/Album 2/Song/Versions/v/v.rpp', project());
      index.update(lib, await scan(storage, lib));
      await index.hashPending(lib.id, (path) async => 'h');
      expect(
        index.issues(kind: ReportKind.titleTooHigh).single.item.path,
        'Band/Loose',
      );

      File(
        p.join(
          root.path,
          'Band',
          'Album',
          'Song',
          'Versions',
          'v',
          'Media',
          'b.wav',
        ),
      ).deleteSync();
      put('$song/Versions/v/Media/c.wav', 'c');
      await rescanAndCompare(lib, song);
      expect(index.hashOf(lib.id, '$song/Versions/v/Media/a.wav'), 'h');
      expect(index.hashOf(lib.id, '$song/Versions/v/Media/c.wav'), isNull);
      expect(index.hashOf(lib.id, 'Band/Album 2/Song/Versions/v/v.rpp'), 'h');

      put('Band/Loose/Versions/w/w.rpp', project());
      await rescanAndCompare(lib, 'Band/Loose');
      expect(
        index.issues(kind: ReportKind.titleTooHigh).single.item.path,
        'Band/Loose',
      );
    });

    test('drops a folder that is no longer a title', () async {
      final lib = library();
      const song = 'Band/Album/Song';
      put('$song/Versions/v/v.rpp', project());
      put('$song/Versions/v/mix/deep.rpp', project());
      put('Band/Album/Other/Versions/v/v.rpp', project());
      index.update(lib, await scan(storage, lib));
      final previous = index.titles().firstWhere((t) => t.path == song);

      File(p.join(root.path, 'Band', 'Album', 'Song', 'Versions', 'v', 'v.rpp'))
          .deleteSync();
      File(
        p.join(
          root.path,
          'Band',
          'Album',
          'Song',
          'Versions',
          'v',
          'mix',
          'deep.rpp',
        ),
      ).deleteSync();
      index.updateTitle(
        lib,
        song,
        await scanTitle(
          storage,
          lib,
          previous,
          stored: index.scanResult(lib.id)!,
        ),
      );

      expect(index.titles().map((t) => t.path), ['Band/Album/Other']);
      expect(index.scanResult(lib.id)!.nodes.keys, isNot(contains(song)));
      expect(index.issues().map((i) => (i.kind, i.item.path)), [
        (ReportKind.orphanNode, '$song/.node.json'),
      ]);
      expect(
        index.files(lib.id).map((f) => f.path),
        isNot(contains('$song/Versions/v/v.rpp')),
      );
    });

    test('stores the library, keeps the journal position', () {
      final lib = library();
      const position = (folder: '.migration/2026-11-12_000000_000', line: 7);
      index.update(lib, const ScanResult(journalPosition: position));
      expect(index.storedTitle(lib.id, 'A/B/C'), isNull);
      expect(index.storedTitle(LibraryId.generate(), 'A/B/C'), isNull);
      final changed = lib.withKnownValues(const [KnownValue('A')]);

      index.updateTitle(changed, 'A/B/C', (
        title: null,
        node: null,
        stamps: const {},
        issues: const Report(),
        corrupted: const [],
        orphanNodes: const [],
        candidate: null,
      ));

      expect(index.libraries().single.knownValues, changed.knownValues);
      expect(index.journalPosition(lib.id), position);
    });

    test('changes nothing when it fails', () {
      final lib = library();
      final song = title(lib.id, 'A', 'B', 'C', versions: [version('v.rpp')]);
      index.update(lib, ScanResult(titles: [song]));
      final before = describe(index, lib.id);
      // A version written twice breaks the key of the versions table.
      final twice = Title(
        id: song.id,
        libraryId: lib.id,
        path: song.path,
        levels: song.levels,
        versions: [version('v.rpp'), version('v.rpp')],
      );

      expect(
        () => index.updateTitle(lib, song.path, (
          title: twice,
          node: null,
          stamps: const {},
          issues: const Report(),
          corrupted: const [],
          orphanNodes: const [],
          candidate: null,
        )),
        throwsA(isA<SqliteException>()),
      );
      expect(describe(index, lib.id), before);
    });
  });

  group('tags', () {
    test('are stored with their title', () {
      final lib = library();
      index.update(
        lib,
        ScanResult(
          titles: [
            title(lib.id, 'A', 'B', 'C', tags: ['live', 'Standard C']),
            title(lib.id, 'A', 'B', 'D'),
          ],
          nodes: const {},
          issues: Report(const {}),
        ),
      );
      final stored = index.titles();
      expect(stored.first.tags, ['live', 'Standard C']);
      expect(stored.last.tags, isEmpty);
    });
  });

  group('TitleSearch', () {
    final lib = LibraryId.generate();
    final alice = MemberId.generate();
    final titles = [
      title(
        lib,
        'Northern Lights',
        'Éclipse',
        'Dancing on a line',
        versions: [version('Drums take.rpp', label: 'chorus B', by: alice)],
      ),
      title(
        lib,
        'Southern Band',
        'Second',
        'Morning coffee',
        versions: [version('beans/roast.rpp')],
      ),
      title(
        lib,
        'Northern Lights',
        'Second',
        'Late night',
        tags: ['standard C', 'live session'],
        versions: [version('Versions/Zephyr/Zephyr.rpp', label: 'Zephyr')],
      ),
    ];
    final search = TitleSearch(titles, memberNames: {alice: 'Alice'});

    List<String> find(String query) =>
        search.search(query).map((t) => t.levels['title']!).toList();

    test('blank query returns every title in order', () {
      expect(find('  '), ['Dancing on a line', 'Morning coffee', 'Late night']);
    });

    test('matches tags, version names, labels and owners', () {
      expect(find('morning'), ['Morning coffee']);
      expect(find('drums'), ['Dancing on a line']);
      expect(find('chorus'), ['Dancing on a line']);
      expect(find('alice'), ['Dancing on a line']);
      expect(find('northern'), ['Dancing on a line', 'Late night']);
      // The whole path of a free tree project, the Versions folder aside.
      expect(find('beans roast'), ['Morning coffee']);
      expect(find('zephyr'), ['Late night']);
      expect(find('versions'), isEmpty);
    });

    test('matches the free tags of a title', () {
      expect(find('session'), ['Late night']);
      expect(find('standard'), ['Late night']);
      expect(find('standard live'), ['Late night']);
    });

    test('combines words, prefixes and diacritics', () {
      expect(find('north late'), ['Late night']);
      expect(find('danc'), ['Dancing on a line']);
      expect(find('eclipse'), ['Dancing on a line']);
      expect(find('ÉCLIPSÉ'), ['Dancing on a line']);
    });

    test('tolerates typos', () {
      expect(find('mornign'), ['Morning coffee']);
      expect(find('cofee'), ['Morning coffee']);
      expect(find('nortern lihgts'), ['Dancing on a line', 'Late night']);
      expect(find('xyz'), isEmpty);
    });

    test('ranks exact matches first', () {
      expect(find('second').length, 2);
      expect(find('late').first, 'Late night');
    });
  });
}
