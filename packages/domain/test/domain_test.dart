import 'dart:convert';
import 'dart:math';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:test/test.dart';

void main() {
  group('tags', () {
    test('are trimmed and unique ignoring case, the first spelling kept', () {
      expect(
        normalizeTags([' live ', 'Live', '', '  ', 'standard C', 'LIVE']),
        ['live', 'standard C'],
      );
      expect(normalizeTags(const []), isEmpty);
    });

    test('known to a set of titles, sorted ignoring case', () {
      Title titled(List<String> tags) => Title(
        id: NodeId.generate(),
        libraryId: LibraryId.generate(),
        path: 'Song',
        levels: const {},
        tags: tags,
      );
      expect(
        knownTags([
          titled(['rehearsal', 'Live']),
          titled(['live', 'cover']),
          titled(const []),
        ]),
        ['cover', 'Live', 'rehearsal'],
      );
    });
  });

  group('ulid', () {
    test('generates valid, time-sortable ids', () {
      final a = newUlid(now: DateTime.utc(2026, 1, 1));
      final b = newUlid(now: DateTime.utc(2026, 1, 2));
      expect(isUlid(a), isTrue);
      expect(a.length, 26);
      expect(a.compareTo(b), lessThan(0));
      expect(
        newUlid(now: DateTime.fromMillisecondsSinceEpoch(0), random: Random(1)),
        startsWith('0000000000'),
      );
    });

    test('rejects invalid ids', () {
      expect(isUlid('not-a-ulid'), isFalse);
      expect(isUlid('01ARZ3NDEKTSV4RRFFQ69G5FAI'), isFalse); // I is excluded
      expect(isUlid('81ARZ3NDEKTSV4RRFFQ69G5FAV'), isFalse); // overflow
      expect(isUlid('01ARZ3NDEKTSV4RRFFQ69G5FAV'), isTrue);
    });

    test('typed ids generate ulids', () {
      expect(isUlid(MemberId.generate()), isTrue);
      expect(isUlid(VersionId.generate()), isTrue);
      expect(isUlid(NodeId.generate()), isTrue);
    });
  });

  group('hlc', () {
    const a = MemberId('A');
    const b = MemberId('B');
    final t0 = DateTime.fromMillisecondsSinceEpoch(1000);

    test('tick advances with wall clock or counter', () {
      final h1 = const Hlc.zero(a).tick(t0);
      expect((h1.millis, h1.counter), (1000, 0));
      final h2 = h1.tick(t0);
      expect((h2.millis, h2.counter), (1000, 1));
      final h3 = h2.tick(DateTime.fromMillisecondsSinceEpoch(500));
      expect((h3.millis, h3.counter), (1000, 2));
      expect(h1 < h2 && h2 < h3, isTrue);
    });

    test('receive moves past remote clock', () {
      const local = Hlc(1000, 3, a);
      const remote = Hlc(2000, 5, b);
      final h = local.receive(remote, t0);
      expect((h.millis, h.counter, h.node), (2000, 6, a));
      expect(h > remote, isTrue);
      final same = local.receive(const Hlc(1000, 7, b), t0);
      expect((same.millis, same.counter), (1000, 8));
      final ahead = local.receive(const Hlc(500, 9, b), t0);
      expect((ahead.millis, ahead.counter), (1000, 4));
    });

    test('equal clocks have equal hash codes', () {
      expect(Hlc(1, 2, a).hashCode, Hlc(1, 2, a).hashCode);
      expect(Hlc(1, 2, a), isNot(Hlc(1, 2, b)));
    });

    test('ties are broken by node', () {
      expect(const Hlc(1, 1, a) < const Hlc(1, 1, b), isTrue);
    });

    test('string form round-trips and sorts like the clock', () {
      const h = Hlc(1700000000000, 42, a);
      expect(Hlc.parse(h.toString()), h);
      expect(
        const Hlc(9, 0, a).toString().compareTo(const Hlc(10, 0, a).toString()),
        lessThan(0),
      );
    });
  });

  group('layout', () {
    test('provides templates with leaf level and default render mapping', () {
      final classic = Layout.classic();
      expect(classic.leaf.key, 'title');
      expect(classic.renderMetadata, {
        'artist': 'artist',
        'album': 'album',
        'title': 'title',
      });
      expect(Layout.projectOriented().levels, hasLength(2));
      expect(Layout.film().leaf.key, 'scene');
    });

    test('enforces 1 to 4 unique levels', () {
      expect(() => Layout(const []), throwsArgumentError);
      expect(
        () => Layout([for (var i = 0; i < 5; i++) LayoutLevel('l$i')]),
        throwsArgumentError,
      );
      expect(
        () => Layout(const [LayoutLevel('a'), LayoutLevel('a')]),
        throwsArgumentError,
      );
    });

    test('labels custom keys with English then key fallback', () {
      const level = LayoutLevel('take', labels: {'en': 'Take', 'fr': 'Prise'});
      expect(level.label('fr'), 'Prise');
      expect(level.label('de'), 'Take');
      expect(const LayoutLevel('take').label('fr'), 'take');
      expect(const LayoutLevel('take').toJson(), {'key': 'take'});
      expect(LayoutLevel.fromJson(level.toJson()).labels, level.labels);
    });

    test('derives tags from a matching path', () {
      final layout = Layout.classic();
      expect(layout.levelsOf(['Artist', Layout.unassigned, 'Song']), {
        'artist': 'Artist',
        'album': '_Unassigned',
        'title': 'Song',
      });
      expect(layout.levelsOf(['Artist', 'Song']), isNull);
    });
  });

  group('library', () {
    test('round-trips .library.json', () {
      final library = Library(
        id: LibraryId.generate(),
        mode: LibraryMode.collab,
        layout: Layout.classic(),
        collab: CollabSettings(
          groupId: GroupId.generate(),
          backendUrl: 'https://example.org',
        ),
      );
      final json =
          jsonDecode(jsonEncode(library.toJson())) as Map<String, Object?>;
      expect(json['schemaVersion'], 1);
      expect(json['mode'], 'collab');
      expect((json['collab'] as Map)['store'], 'journal');
      final read = Library.fromJson(json);
      expect(read.id, library.id);
      expect(read.mode, LibraryMode.collab);
      expect(read.layout!.levels.map((l) => l.key), [
        'artist',
        'album',
        'title',
      ]);
      expect(
        (json['layout'] as Map)['levels'],
        everyElement(isNot(contains('labels'))),
      );
      expect(read.collab!.groupId, library.collab!.groupId);
      expect(read.collab!.backendUrl, 'https://example.org');
    });

    test('round-trips the creator and the ready flag of a collab library', () {
      final creator = MemberId.generate();
      final library = Library(
        id: LibraryId.generate(),
        mode: LibraryMode.collab,
        layout: Layout.classic(),
        collab: CollabSettings(groupId: GroupId.generate(), createdBy: creator),
      );
      final json =
          jsonDecode(jsonEncode(library.toJson())) as Map<String, Object?>;
      expect((json['collab'] as Map)['ready'], false);
      final read = Library.fromJson(json).collab!;
      expect(read.createdBy, creator);
      expect(read.ready, isFalse);

      final ready = CollabSettings.fromJson({
        'groupId': GroupId.generate(),
        'store': 'journal',
        'ready': true,
      });
      expect(ready.ready, isTrue);
      expect(ready.createdBy, isNull);
    });

    test('reads a collab block written before createdBy and ready', () {
      final read = CollabSettings.fromJson({
        'groupId': GroupId.generate(),
        'store': 'journal',
      });
      expect(read.createdBy, isNull);
      expect(read.ready, isFalse);
      expect(read.toJson().containsKey('createdBy'), isFalse);
    });

    test('omits collab block outside collab mode', () {
      final json = Library(
        id: LibraryId.generate(),
        mode: LibraryMode.local,
        layout: Layout.classic(),
      ).toJson();
      expect(json.containsKey('collab'), isFalse);
    });

    test('enforces mode rules', () {
      final id = LibraryId.generate();
      expect(
        Library(id: id, mode: LibraryMode.local, layout: null).isFreeTree,
        isTrue,
      );
      expect(
        () => Library(id: id, mode: LibraryMode.cloud, layout: null),
        throwsArgumentError,
      );
      expect(
        () =>
            Library(id: id, mode: LibraryMode.collab, layout: Layout.classic()),
        throwsArgumentError,
      );
      expect(
        () => Library(
          id: id,
          mode: LibraryMode.cloud,
          layout: Layout.classic(),
          collab: CollabSettings(groupId: GroupId.generate()),
        ),
        throwsArgumentError,
      );
    });

    test('rejects unknown schema version', () {
      expect(
        () => Library.fromJson({'schemaVersion': 2}),
        throwsFormatException,
      );
    });
  });

  group('version metadata', () {
    test('stores only the version id in EXTSTATE', () {
      final meta = VersionMetadata(
        id: VersionId.generate(),
        owner: MemberId.generate(),
        label: 'chorus B',
      );
      expect(meta.toExtState(), {'VERSIONID': meta.id});
      final read = VersionMetadata.fromExtState(meta.toExtState())!;
      expect((read.id, read.owner, read.label), (meta.id, null, ''));
    });

    test('reads the id case-insensitively, ignoring owner and label', () {
      final read = VersionMetadata.fromExtState({
        'versionid': 'V',
        'OWNER': 'M',
        'LABEL': 'old',
      })!;
      expect((read.id, read.owner, read.label), ('V', null, ''));
      expect(VersionMetadata.fromExtState({'OWNER': 'M'}), isNull);
      expect(VersionMetadata.fromExtState({'VERSIONID': ''}), isNull);
      expect(VersionMetadata.fromExtState(const {}), isNull);
    });

    test('replaces the metadata of a version', () {
      final v = Version(fileName: 'a.rpp', modified: DateTime(2026), size: 1);
      const m = VersionMetadata(id: VersionId('V'), label: 'x');
      final copy = v.withMetadata(m);
      expect((copy.fileName, copy.size, copy.metadata), ('a.rpp', 1, m));
    });

    test('places a version in its folder with its sizes', () {
      const m = VersionMetadata(id: VersionId('V'));
      final v = Version(
        fileName: 'a/a.rpp',
        modified: DateTime(2026),
        size: 1,
        tempo: 90,
        metadata: m,
      ).withSizes('a', {SizeCategory.project: 3, SizeCategory.history: 4});
      expect((v.folder, v.size, v.tempo, v.metadata), ('a', 7, 90.0, m));
      expect(v.sizes[SizeCategory.history], 4);
    });

    test('shows its path below Versions, whole in a free tree', () {
      Version v(String fileName, String? folder) => Version(
        fileName: fileName,
        modified: DateTime(2026),
        size: 1,
        folder: folder,
      );
      expect(v('Versions/a/a.rpp', 'a').displayPath, 'a/a.rpp');
      expect(v('sub/b.rpp', null).displayPath, 'sub/b.rpp');
    });
  });

  group('title', () {
    Version version(String fileName, {String? id}) => Version(
      fileName: fileName,
      modified: DateTime.utc(2026),
      size: 1,
      metadata: id == null
          ? null
          : VersionMetadata(id: VersionId(id), owner: const MemberId('M')),
    );

    test('a title of the repository is read only', () {
      Title of(RootKind source) => Title(
        id: NodeId.generate(),
        libraryId: LibraryId.generate(),
        path: 'Artist/Album/Song',
        levels: const {},
        source: source,
      );
      expect(of(RootKind.workspace).isReadOnly, isFalse);
      expect(of(RootKind.repository).isReadOnly, isTrue);
    });

    test('keys version statuses by version id, else by file name', () {
      final adopted = version('a.rpp', id: 'V1');
      final free = version('sub/b.rpp');
      final title = Title(
        id: NodeId.generate(),
        libraryId: LibraryId.generate(),
        path: 'Artist/Album/Song',
        levels: const {'title': 'Song'},
        versions: [adopted, free],
        versionStatuses: const {'V1': 'done', 'sub/b.rpp': 'idea'},
      );
      expect((adopted.isAdopted, adopted.key), (true, 'V1'));
      expect((free.isAdopted, free.key), (false, 'sub/b.rpp'));
      expect(title.statusOf(adopted), 'done');
      expect(title.statusOf(free), 'idea');
      expect(title.statusOf(version('c.rpp')), isNull);
    });

    test('derives the title status from its versions', () {
      Title title(Map<String, String> statuses) => Title(
        id: const NodeId('T'),
        libraryId: const LibraryId('L'),
        path: 'Song',
        levels: const {},
        versions: [
          version('a/a.rpp', id: 'V1'),
          version('b/b.rpp', id: 'V2'),
          version('c/c.rpp', id: 'V3'),
        ],
        versionStatuses: statuses,
      );
      expect(title({}).status, isNull);
      // The highest in the order of the statuses; a status of a version
      // that no longer exists does not count.
      expect(
        title({'V1': 'writing', 'V2': 'mixing', 'V3': 'idea', 'V9': 'done'})
            .status,
        'mixing',
      );
      // A custom status ranks below the known ones.
      expect(title({'V1': 'live', 'V2': 'idea'}).status, 'idea');
      expect(title({'V1': 'live', 'V2': 'demo'}).status, 'live');
    });

    test('finds versions sharing a version id', () {
      Title title(String path, List<Version> versions) => Title(
        id: NodeId.generate(),
        libraryId: const LibraryId('L'),
        path: path,
        levels: const {},
        versions: versions,
      );
      final first = title('A', [version('a.rpp', id: 'V1'), version('b.rpp')]);
      final second = title('B', [
        version('c.rpp', id: 'V1'),
        version('d.rpp', id: 'V2'),
      ]);
      final duplicates = duplicateVersions([first, second]);
      expect(duplicates.keys, ['V1']);
      expect(
        [for (final (t, v) in duplicates['V1']!) '${t.path}/${v.fileName}'],
        ['A/a.rpp', 'B/c.rpp'],
      );
    });
  });

  test('plugin refs round-trip JSON and compare by value', () {
    final plugin = PluginRef(
      kind: 'VST3',
      name: 'ReaEQ (Cockos)',
      identifier: 'reaeq.vst3',
    );
    final read = PluginRef.fromJson(
      jsonDecode(jsonEncode(plugin.toJson())) as Map<String, Object?>,
    );
    expect(read, plugin);
    expect(read.hashCode, plugin.hashCode);
    expect(
      read,
      isNot(PluginRef(kind: 'JS', name: plugin.name, identifier: 'x')),
    );
  });

  test('storage entries and exports hold their values', () {
    final entry = StorageEntry(
      path: 'a/b.rpp',
      isDirectory: false,
      size: 3,
      modified: DateTime.utc(2026),
    );
    expect((entry.path, entry.isDirectory, entry.size), ('a/b.rpp', false, 3));
    expect(CanonicalExport([]).records, isEmpty);
  });

  test('media presence follows size', () {
    expect(const MediaRef('Media/a.wav', size: 10).isPresent, isTrue);
    expect(const MediaRef('Media/b.wav').isPresent, isFalse);
  });

  group('sync state', () {
    SyncState s(String? base, String? local, String? remote) =>
        SyncState.of(base: base, local: local, remote: remote);

    test('derives state from hashes', () {
      expect(s(null, null, 'r'), SyncState.notCheckedOut);
      expect(s('h', 'h', 'h'), SyncState.upToDate);
      expect(s('h', 'l', 'h'), SyncState.localChanges);
      expect(s('h', 'h', 'r'), SyncState.remoteChanges);
      expect(s('h', 'l', 'r'), SyncState.conflict);
      expect(s('h', 'x', 'x'), SyncState.upToDate);
    });

    test('handles files missing on one side', () {
      expect(s(null, 'l', null), SyncState.localChanges);
      expect(s('h', 'h', null), SyncState.remoteChanges);
      expect(s('h', 'l', null), SyncState.conflict);
      expect(s(null, 'l', 'r'), SyncState.conflict);
    });
  });

  test('collab filter matches entity and fields', () {
    const author = MemberId('M');
    final record = CollabRecord(
      uid: newUlid(),
      groupId: const GroupId('G'),
      libraryId: const LibraryId('L'),
      entity: CollabEntity.task,
      author: author,
      hlc: const Hlc(1, 0, author),
      fields: const {'titleId': 'T', 'done': false},
    );
    expect(const CollabFilter().matches(record), isTrue);
    expect(
      const CollabFilter(
        entity: CollabEntity.task,
        fields: {'titleId': 'T'},
      ).matches(record),
      isTrue,
    );
    expect(
      const CollabFilter(entity: CollabEntity.note).matches(record),
      isFalse,
    );
    expect(const CollabFilter(fields: {'done': true}).matches(record), isFalse);
  });

  group('report', () {
    test('sorts non-empty sections by level, then kind', () {
      final report = Report({
        ReportKind.folderMoved: [const ReportItem('/a')],
        ReportKind.projectTooShallow: const [],
        ReportKind.orphanNode: [const ReportItem('/a/.node.json')],
        ReportKind.scanFailed: [const ReportItem('/b', 'boom')],
      });
      expect(
        [for (final (kind, _) in report.sections) kind],
        [ReportKind.scanFailed, ReportKind.orphanNode, ReportKind.folderMoved],
      );
      expect(report.hasErrors, isTrue);
      expect(report.hasWarnings, isTrue);
      expect(report.isEmpty, isFalse);
      expect(
        report.toString(),
        'scanFailed (1)\n  /b: boom\n'
        'orphanNode (1)\n  /a/.node.json\n'
        'folderMoved (1)\n  /a',
      );
    });

    group('summary', () {
      List<ReportItem> items(int n) => [
        for (var i = 1; i <= n; i++) ReportItem('/p$i'),
      ];

      String lines(int from, int to) =>
          [for (var i = from; i <= to; i++) '  /p$i'].join('\n');

      test('lists fewer than 10 items in full, like toString', () {
        final report = Report({ReportKind.orphanNode: items(3)});
        expect(report.summary(), 'orphanNode (3)\n${lines(1, 3)}');
        expect(report.summary(), report.toString());
      });

      test('lists exactly 10 items without a "more" line', () {
        final report = Report({ReportKind.orphanNode: items(10)});
        expect(report.summary(), 'orphanNode (10)\n${lines(1, 10)}');
      });

      test('cuts after 10 items and counts the others', () {
        final report = Report({ReportKind.orphanNode: items(13)});
        expect(
          report.summary(),
          'orphanNode (13)\n${lines(1, 10)}\n  … 3 more',
        );
        expect(
          report.summary(perKind: 2),
          'orphanNode (13)\n${lines(1, 2)}\n  … 11 more',
        );
      });

      test('cuts each kind on its own', () {
        final report = Report({
          ReportKind.folderMoved: items(11),
          ReportKind.scanFailed: [const ReportItem('/b', 'boom')],
          ReportKind.orphanNode: items(12),
        });
        expect(
          report.summary(),
          'scanFailed (1)\n  /b: boom\n'
          'orphanNode (12)\n${lines(1, 10)}\n  … 2 more\n'
          'folderMoved (11)\n${lines(1, 10)}\n  … 1 more',
        );
      });

      test('is empty for an empty report', () {
        expect(const Report().summary(), '');
      });
    });

    test('items of misplaced folders name their level and target', () {
      const item = ReportItem.misplaced(
        'Song',
        level: LayoutLevel('title'),
        target: '_Unassigned/_Unassigned/Song',
      );
      expect(item.toString(), 'Song [title] -> _Unassigned/_Unassigned/Song');
      expect(
        item,
        const ReportItem.misplaced(
          'Song',
          level: LayoutLevel('title'),
          target: '_Unassigned/_Unassigned/Song',
        ),
      );
      expect(item, isNot(const ReportItem('Song')));
      expect(item.withPath('/lib/Song').target, item.target);
      expect(
        const ReportItem('a', 'x').withPath('b'),
        const ReportItem('b', 'x'),
      );
      expect(
        item.hashCode,
        isNot(
          const ReportItem.misplaced('Song', level: LayoutLevel('x')).hashCode,
        ),
      );
      expect(
        const ReportItem.misplaced(
          'X',
          level: LayoutLevel('artist'),
        ).toString(),
        'X [artist]',
      );
    });

    test('adds up two reports', () {
      const empty = Report({ReportKind.projectTooShallow: []});
      expect(empty.isEmpty, isTrue);
      expect(empty.hasErrors, isFalse);
      expect(empty.hasWarnings, isFalse);
      final sum =
          const Report({
            ReportKind.mediaMoved: [ReportItem('a')],
          }) +
          const Report({
            ReportKind.mediaMoved: [ReportItem('b')],
            ReportKind.corrupted: [ReportItem('c')],
          });
      expect(sum.items[ReportKind.mediaMoved], [
        const ReportItem('a'),
        const ReportItem('b'),
      ]);
      expect(sum.items[ReportKind.corrupted], [const ReportItem('c')]);
      expect(const ReportItem('a').hashCode, const ReportItem('a').hashCode);
      expect(const ReportItem('a', 'x'), isNot(const ReportItem('a')));
    });

    group('groups', () {
      Report grouped(
        String title,
        String source,
        ReportKind kind,
        String path,
      ) => Report.grouped([
        ReportTitleGroup(
          title,
          const Report({
            ReportKind.fileMovedToAssets: [ReportItem('t')],
          }),
          [
            ReportVersionGroup(
              source,
              'Take',
              owner: 'Alice',
              status: 'final',
              folder: 'T/Versions/Take',
              report: Report({
                kind: [ReportItem(path)],
              }),
            ),
          ],
        ),
      ]);

      test('are seen by the flat view, by level too', () {
        final report =
            grouped('T', 'T/a.rpp', ReportKind.fixFailed, 'T/a.rpp') +
            const Report({
              ReportKind.scanFailed: [ReportItem('z')],
            });

        expect(report.items.keys, {
          ReportKind.fileMovedToAssets,
          ReportKind.fixFailed,
          ReportKind.scanFailed,
        });
        expect(report.hasErrors, isTrue);
        expect(report.ungrouped.keys, {ReportKind.scanFailed});
        expect(report.sections.map((s) => s.$1), [
          ReportKind.scanFailed,
          ReportKind.fixFailed,
          ReportKind.fileMovedToAssets,
        ]);
      });

      test('of the same title and version are merged by +', () {
        final sum =
            grouped('T', 'T/a.rpp', ReportKind.mediaMoved, 'x') +
            grouped('T', 'T/a.rpp', ReportKind.mediaCopied, 'y') +
            grouped('U', 'U/b.rpp', ReportKind.mediaMoved, 'z');

        expect(sum.groups.map((g) => g.title), ['T', 'U']);
        final merged = sum.groups.first;
        expect(merged.report.items[ReportKind.fileMovedToAssets], hasLength(2));
        expect(merged.versions, hasLength(1));
        expect(merged.versions.single.label, 'Take');
        expect(merged.versions.single.report.items.keys, {
          ReportKind.mediaMoved,
          ReportKind.mediaCopied,
        });
        // Without groups, the sum has none.
        expect((const Report() + const Report()).groups, isEmpty);
      });

      test('a version with a new source is added to its title', () {
        final sum =
            grouped('T', 'T/a.rpp', ReportKind.mediaMoved, 'x') +
            grouped('T', 'T/b.rpp', ReportKind.mediaMoved, 'y');

        expect(sum.groups.single.versions.map((v) => v.source), [
          'T/a.rpp',
          'T/b.rpp',
        ]);
      });

      test('are kept when the lines and header paths are mapped', () {
        final mapped = grouped('T', 'T/a.rpp', ReportKind.mediaMoved, 'x').map(
          (kind, item) => item.withPath('/lib/${item.path}'),
          path: (path) => '/lib/$path',
        );

        final group = mapped.groups.single;
        expect(group.title, '/lib/T');
        expect(group.report.items[ReportKind.fileMovedToAssets], [
          const ReportItem('/lib/t'),
        ]);
        final version = group.versions.single;
        expect(version.folder, '/lib/T/Versions/Take');
        expect(version.owner, 'Alice');
        expect(version.status, 'final');
        expect(version.source, 'T/a.rpp');
        expect(version.report.items[ReportKind.mediaMoved], [
          const ReportItem('/lib/x'),
        ]);
        // A version left as it is has no folder to map.
        final left = Report.grouped([
          const ReportTitleGroup('T', Report(), [
            ReportVersionGroup('T/a.rpp', 'a'),
          ]),
        ]).map((kind, item) => item, path: (path) => '/lib/$path');
        expect(left.groups.single.versions.single.folder, isNull);
        // Without a path mapping, the headers are kept.
        expect(const Report().map((kind, item) => item).groups, isEmpty);
        expect(
          grouped(
            'T',
            'T/a.rpp',
            ReportKind.mediaMoved,
            'x',
          ).map((kind, item) => item).groups.single.title,
          'T',
        );
      });
    });
  });

  group('known values', () {
    const band = KnownValue('Band', [
      KnownValue('First album'),
      KnownValue(Layout.unassigned),
    ]);
    const solo = KnownValue('Solo', [KnownValue('Live')]);
    const values = [band, solo];

    test('round-trip through .library.json', () {
      final library = Library(
        id: LibraryId('L'),
        mode: LibraryMode.local,
        layout: Layout.classic(),
      );
      expect(library.toJson().containsKey('knownValues'), isFalse);
      final json = jsonDecode(
        jsonEncode(library.withKnownValues(values).toJson()),
      );
      final read = Library.fromJson((json as Map).cast());
      expect(read.knownValues, values);
      expect(read.layout!.levels.length, 3);
      expect(Library.fromJson(library.toJson()).knownValues, isEmpty);
      expect(read.members, isEmpty);
    });

    test('withReady sets ready, only for a collab library', () {
      final collab = Library(
        id: LibraryId('L'),
        mode: LibraryMode.collab,
        layout: Layout.classic(),
        collab: CollabSettings(groupId: GroupId('G'), createdBy: MemberId('A')),
      );
      expect(collab.collab!.ready, isFalse);
      final ready = collab.withReady();
      expect(ready.collab!.ready, isTrue);
      expect(ready.collab!.createdBy, 'A');
      expect(ready.collab!.groupId, 'G');
      expect(
        () => Library(
          id: LibraryId('L'),
          mode: LibraryMode.local,
          layout: Layout.classic(),
        ).withReady(),
        throwsStateError,
      );
    });

    test('members round-trip through .library.json', () {
      const alice = Member(MemberId('A'), 'Alice');
      final library =
          Library(
            id: LibraryId('L'),
            mode: LibraryMode.local,
            layout: Layout.classic(),
          ).withKnownValues(values).withMembers([
            alice,
            Member(MemberId('B'), 'Bob'),
          ]);
      expect(library.toJson()['members'], [
        {'memberId': 'A', 'name': 'Alice'},
        {'memberId': 'B', 'name': 'Bob'},
      ]);
      final read = Library.fromJson(
        (jsonDecode(jsonEncode(library.toJson())) as Map).cast(),
      );
      expect(read.members, library.members);
      expect(read.withKnownValues(const []).members, library.members);
      expect(read.knownValues, values);
      expect(alice.hashCode, const Member(MemberId('A'), 'Alice').hashCode);
      expect(alice, isNot(const Member(MemberId('A'), 'Bob')));
      expect(
        band.hashCode,
        const KnownValue('Band', [
          KnownValue('First album'),
          KnownValue(Layout.unassigned),
        ]).hashCode,
      );
      expect(band, isNot(const KnownValue('Band', [KnownValue('x')])));
      expect(band, isNot(const KnownValue('Band')));
      expect(band.toString(), 'Band(First album, _Unassigned)');
    });

    test('are complete with one value per intermediate level', () {
      expect(values.problemFor(3), isNull);
      expect(const <KnownValue>[].problemFor(3), KnownValuesProblem.empty);
      expect(
        const [KnownValue('Band')].problemFor(3),
        KnownValuesProblem.missingChild,
      );
      expect(values.problemFor(2), KnownValuesProblem.tooDeep);
      expect(
        const [KnownValue('A'), KnownValue('A')].problemFor(2),
        KnownValuesProblem.duplicate,
      );
      expect(const [KnownValue('A')].problemFor(2), isNull);
      expect(const <KnownValue>[].problemFor(1), isNull);
      expect(const [KnownValue('A')].problemFor(1), KnownValuesProblem.tooDeep);
    });

    test('know paths, find values and add new ones', () {
      expect(values.knows(['Band', 'First album']), isTrue);
      expect(values.knows([Layout.unassigned, Layout.unassigned]), isTrue);
      expect(values.knows([Layout.unassigned, 'Anything']), isFalse);
      expect(values.knows(['Band', Layout.unassigned]), isTrue);
      expect(values.knows(['Band', 'Other']), isFalse);
      expect(values.knows(['Other']), isFalse);
      expect(values.pathsOf('Live'), [
        ['Solo', 'Live'],
      ]);
      expect(values.pathsOf('Band'), [
        ['Band'],
      ]);
      expect(values.pathsOf('Nothing'), isEmpty);

      expect(values.withPath(['Band', 'First album']), values);
      expect(values.withPath(const []), values);
      expect(values.withPath(['Band', 'Second']), [
        const KnownValue('Band', [
          KnownValue('First album'),
          KnownValue(Layout.unassigned),
          KnownValue('Second'),
        ]),
        solo,
      ]);
      expect(values.withoutPath(['Band', 'First album']), [
        const KnownValue('Band', [KnownValue(Layout.unassigned)]),
        solo,
      ]);
      expect(values.withoutPath(['Solo']), [band]);
      expect(values.withoutPath(const []), values);
      expect(values.paths, [
        ['Band'],
        ['Band', 'First album'],
        ['Band', Layout.unassigned],
        ['Solo'],
        ['Solo', 'Live'],
      ]);
      expect(values.withPath(['New', 'One']), [
        band,
        solo,
        const KnownValue('New', [KnownValue('One')]),
      ]);
    });
  });
}
