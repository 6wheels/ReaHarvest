import 'dart:convert';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:reaharvest_rpp/reaharvest_rpp.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

const song = 'Band/Album/Song';

StorageEntry entry(String path, {bool directory = false}) => StorageEntry(
  path: path,
  isDirectory: directory,
  size: 1,
  modified: DateTime(2026),
);

/// Facts of a fix built in memory: [files] and [projects] (with their
/// facts) by path, listed when inside [root]; [target] exists when
/// [targetNames] is given.
FixFacts facts({
  Set<String> files = const {},
  Set<String> dirs = const {},
  Map<String, ProjectFacts> projects = const {},
  Map<String, String> unreadable = const {},
  Set<String> titles = const {},
  String root = song,
  String? target,
  Set<String>? targetNames,
  Map<String, ProjectFacts> others = const {},
  Map<String, String> othersUnreadable = const {},
}) {
  final all = {
    ...files,
    ...projects.keys,
    ...others.keys,
    ...othersUnreadable.keys,
  };
  return FixFacts(
    others: others,
    othersUnreadable: othersUnreadable,
    entries: [
      for (final path in all)
        if (path.startsWith('$root/')) entry(path),
      for (final dir in dirs) entry(dir, directory: true),
      if (!all.contains('$root/.node.json')) entry('$root/.node.json'),
    ],
    projects: projects,
    unreadable: unreadable,
    titles: titles,
    files: {for (final path in all) path: entry(path)},
    target: targetNames == null ? null : entry(target!, directory: true),
    targetNames: targetNames ?? const {},
  );
}

/// Facts of an adopted project referencing [media], record path `Media`,
/// render folder [render].
ProjectFacts project(
  List<String> media, {
  Set<String> named = const {},
  String? render = 'Renders',
  String? pattern,
}) => ProjectFacts(
  media,
  recordPath: const ['Media', ''],
  renderFile: render,
  renderPattern: pattern,
  namedFiles: named,
  versionId: const VersionId('01JADOPTED'),
);

FixVersion version(String source, String folder) =>
    FixVersion(source, folder: folder, label: folder);

OrganizeTitle organize(List<FixVersion> versions) =>
    OrganizeTitle(song, song, versions, level: 'title');

/// Moves and copies of [plan], as text.
List<String> files(MediaPlan plan) => [
  for (final op in plan.operations)
    if (op is MoveFile || op is CopyFile) '$op',
];

/// Project referencing [media], with the record path [record].
String rpp(List<String> media, {String record = 'audio-files'}) => [
  '<REAPER_PROJECT 0.1 "7.0" 0',
  '  RECORD_PATH "$record" ""',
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
  '',
].join('\n');

void main() {
  test('hashes a streamed content with XXH3-64', () async {
    expect(await xxh3Hash(const Stream.empty()), '2d06800538d394c2');
    expect(
      await xxh3Hash(Stream.fromIterable([utf8.encode('a'), utf8.encode('b')])),
      await xxh3Hash(Stream.value(utf8.encode('ab'))),
    );
  });

  group('plan', () {
    test('a media is copied for each user, moved for the last one', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a'), version('$song/b.rpp', 'b')]),
        facts(
          files: {'$song/x.wav'},
          projects: {
            '$song/a.rpp': project(['x.wav']),
            '$song/b.rpp': project(['x.wav']),
          },
        ),
      );

      expect(files(plan), [
        'move $song/a.rpp -> $song/Versions/a/a.rpp',
        'copy $song/x.wav -> $song/Versions/a/Media/x.wav',
        'move $song/b.rpp -> $song/Versions/b/b.rpp',
        'move $song/x.wav -> $song/Versions/b/Media/x.wav',
      ]);
      expect(countPlan(plan), (moved: 1, copied: 1, rewritten: 2, blocked: 0));
    });

    test('a media used by a project outside the fix is copied', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/x.wav'},
          projects: {
            '$song/a.rpp': project(['x.wav']),
          },
        ),
        usage: {
          '$song/x.wav': ['$song/a.rpp', 'Other/o.rpp'],
        },
      );

      expect(
        files(plan).last,
        'copy $song/x.wav -> $song/Versions/a/Media/x.wav',
      );
    });

    test('a folder whose files are used from outside is not moved', () {
      final plan = planFix(
        organize([version('$song/v1/a.rpp', 'Take')]),
        facts(
          files: {'$song/v1/Media/x.wav'},
          projects: {
            '$song/v1/a.rpp': project([r'Media\x.wav']),
          },
        ),
        usage: {
          '$song/v1/Media/x.wav': ['$song/v1/a.rpp', 'Other/o.rpp'],
        },
      );

      expect(files(plan), [
        'move $song/v1/a.rpp -> $song/Versions/Take/a.rpp',
        'copy $song/v1/Media/x.wav -> $song/Versions/Take/Media/x.wav',
      ]);
    });

    test('a folder whose files a version left intact uses stays', () {
      final plan = planFix(
        organize([
          version('$song/v1/a.rpp', 'Take'),
          version('$song/b.rpp', 'b'),
        ]),
        facts(
          files: {'$song/v1/Media/x.wav'},
          projects: {
            '$song/v1/a.rpp': project([r'Media\x.wav']),
            '$song/b.rpp': project([r'v1\Media\x.wav', 'gone.wav']),
          },
        ),
      );

      expect(files(plan), [
        'move $song/v1/a.rpp -> $song/Versions/Take/a.rpp',
        'copy $song/v1/Media/x.wav -> $song/Versions/Take/Media/x.wav',
      ]);
      expect(plan.blocked.items[ReportKind.missingMedia], hasLength(1));
    });

    test('the operations and the report keep the version of each item', () {
      final plan = planFix(
        organize([
          version('$song/v1/a.rpp', 'Take'),
          version('$song/b.rpp', 'b'),
        ]),
        facts(
          files: {'$song/v1/Media/x.wav'},
          projects: {
            '$song/v1/a.rpp': project([r'Media\x.wav']),
            '$song/b.rpp': project([r'v1\Media\x.wav', 'gone.wav']),
          },
        ),
      );

      final [take, left] = plan.blocked.groups.single.versions;
      expect(plan.blocked.groups.single.title, song);
      expect(plan.blocked.groups.single.report.isEmpty, isTrue);
      expect(take.label, 'Take');
      expect(take.folder, '$song/Versions/Take');
      expect(take.report.isEmpty, isTrue);
      // Left intact: no folder, and the reason under its version.
      expect(left.folder, isNull);
      expect(left.report.items[ReportKind.missingMedia], hasLength(1));
      expect(plan.blocked.items[ReportKind.missingMedia], hasLength(1));
      expect(
        {
          for (final op in plan.operations)
            if (op is MoveFile) op.version,
          for (final op in plan.operations)
            if (op is CopyFile) op.version,
          for (final op in plan.operations)
            if (op is RewriteProject) op.version,
          for (final op in plan.operations)
            if (op is SetVersionEntries) op.version,
        },
        {'$song/v1/a.rpp'},
      );
    });

    test('what belongs to no version stays under the title', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/x.wav', '$song/notes.txt'},
          projects: {
            '$song/a.rpp': project(['x.wav'], named: {'notes.txt'}),
          },
        ),
      );

      final group = plan.blocked.groups.single;
      expect(group.report.items[ReportKind.referencedByPlugin], hasLength(1));
      expect(group.versions.single.report.isEmpty, isTrue);
    });

    test('a title is not moved away from what a version left uses', () {
      final plan = planFix(
        OrganizeTitle(song, 'Band/Other/Song', [
          version('$song/a.rpp', 'a'),
        ], level: 'title'),
        facts(
          files: {'Band/Album/x.wav'},
          projects: {
            '$song/a.rpp': project([r'..\x.wav', 'gone.wav']),
          },
        ),
      );

      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single.detail,
        contains('Band/Album/x.wav'),
      );
    });

    test('forced, a title is moved and its versions organized', () {
      final plan = planFix(
        OrganizeTitle(
          song,
          'Band/Other/Song',
          [version('$song/a.rpp', 'a')],
          level: 'title',
          force: true,
        ),
        facts(
          files: {'Band/Album/x.wav'},
          projects: {
            '$song/a.rpp': project([r'..\x.wav', 'gone.wav']),
          },
        ),
      );

      expect(files(plan), [
        'move $song -> Band/Other/Song',
        'move Band/Other/Song/a.rpp -> Band/Other/Song/Versions/a/a.rpp',
        'move Band/Album/x.wav -> Band/Other/Song/Versions/a/Media/x.wav',
      ]);
      expect(plan.blocked.items[ReportKind.missingMedia], hasLength(1));
    });

    test('a name taken after the title moved fails the whole fix', () {
      final plan = planFix(
        OrganizeTitle(song, 'Band/Other/Song', [
          version('$song/a.rpp', 'a'),
        ], level: 'title'),
        facts(
          files: {'$song/one/x.wav', '$song/two/x.wav'},
          projects: {
            '$song/a.rpp': project([r'one\x.wav', r'two\x.wav']),
          },
        ),
      );

      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single.detail,
        '$song/a.rpp: Name taken in its media folder: x.wav',
      );
    });

    test('a version left for a name clash shows no target folder', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a'), version('$song/b.rpp', 'b')]),
        facts(
          files: {'$song/one/x.wav', '$song/two/x.wav', '$song/y.wav'},
          projects: {
            '$song/a.rpp': project([r'one\x.wav', r'two\x.wav']),
            '$song/b.rpp': project(['y.wav']),
          },
        ),
      );

      final [left, organized] = plan.blocked.groups.single.versions;
      expect(left.report.items[ReportKind.fixFailed], hasLength(1));
      expect(left.folder, isNull);
      expect(organized.folder, '$song/Versions/b');
    });

    test('a project moved into its own folder moves alone', () {
      final plan = planFix(
        MoveProject(
          version('Loose/v1/v1.rpp', 'Take'),
          'Loose/v1/New',
          level: 'title',
        ),
        facts(root: 'Loose', projects: {'Loose/v1/v1.rpp': project(const [])}),
      );

      expect(files(plan), [
        'move Loose/v1/v1.rpp -> Loose/v1/New/Versions/Take/v1.rpp',
      ]);
    });

    test('a title used from outside is not moved', () {
      final plan = planFix(
        OrganizeTitle(song, 'Band/Other/Song', [
          version('$song/a.rpp', 'a'),
        ], level: 'title'),
        facts(
          files: {'$song/x.wav'},
          projects: {
            '$song/a.rpp': project(['x.wav']),
          },
        ),
        usage: {
          '$song/x.wav': ['$song/a.rpp', 'Band/Album/B/b.rpp'],
        },
      );

      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single.detail,
        contains('uses $song/x.wav'),
      );
    });

    test('a reserved or invalid version folder name is not used', () {
      final plan = planFix(
        organize([
          version('$song/a.rpp', 'Media'),
          version('$song/b.rpp', 'b/c'),
        ]),
        facts(
          projects: {
            '$song/a.rpp': project(const []),
            '$song/b.rpp': project(const []),
          },
        ),
      );

      expect(files(plan), [
        'move $song/a.rpp -> $song/Versions/Media (2)/a.rpp',
      ]);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single,
        const ReportItem('$song/b.rpp', 'Invalid folder name: b/c'),
      );
    });

    test('a version folder with a subproject moves whole', () {
      final plan = planFix(
        organize([version('$song/v1/v1.rpp', 'Verse')]),
        facts(
          files: {'$song/v1/Renders/mix.wav'},
          projects: {
            '$song/v1/v1.rpp': project([r'Media\sub.rpp']),
            '$song/v1/Media/sub.rpp': project(const []),
          },
        ),
      );

      expect(files(plan), ['move $song/v1 -> $song/Versions/Verse']);
    });

    test('a project used as a subproject outside stays, unless forced', () {
      MediaPlan planned({bool force = false}) => planFix(
        OrganizeTitle(
          song,
          song,
          [version('$song/a.rpp', 'a')],
          level: 'title',
          force: force,
        ),
        facts(
          files: {'$song/a.rpp-PROX'},
          projects: {'$song/a.rpp': project(const [])},
        ),
        usage: {
          '$song/a.rpp': ['Band/Other/T/m.rpp'],
        },
      );

      final plan = planned();
      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single.detail,
        contains('Used as a subproject by Band/Other/T/m.rpp'),
      );
      // Forced: it moves, its proxy file along.
      expect(files(planned(force: true)), [
        'move $song/a.rpp -> $song/Versions/a/a.rpp',
        'move $song/a.rpp-PROX -> $song/Versions/a/a.rpp-PROX',
      ]);
    });

    test('counts only what is left as it is', () {
      final counts = countPlan((
        operations: const [],
        blocked: Report({
          ReportKind.fileRenamed: [const ReportItem('$song/a (2)', 'a')],
          ReportKind.statusFromFolder: [const ReportItem('$song/b')],
          ReportKind.fixFailed: [const ReportItem('$song/c.rpp')],
        }),
      ));

      expect(counts.blocked, 1);
    });

    test('a project in a reserved folder never moves it', () {
      final plan = planFix(
        organize([version('$song/Media/a.rpp', 'a')]),
        facts(projects: {'$song/Media/a.rpp': project(const [])}),
      );

      expect(files(plan), ['move $song/Media/a.rpp -> $song/Versions/a/a.rpp']);
    });

    test('a version of a title named Unsorted is copied, not moved', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          // Only the title Unsorted itself is a title, not its album.
          titles: {'band/album/unsorted'},
          projects: {
            '$song/a.rpp': project([r'..\Unsorted\v\sub.rpp']),
            'Band/Album/Unsorted/v/sub.rpp': project(const []),
          },
        ),
      );

      expect(files(plan), contains(startsWith('copy Band/Album/Unsorted/v/')));
      expect(
        files(plan).where((f) => f.startsWith('move Band/Album/Unsorted')),
        isEmpty,
      );
    });

    test('a project in the Unsorted folder of a title is moved', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          titles: {song.toLowerCase()},
          projects: {
            '$song/a.rpp': project([r'Unsorted\sub.rpp']),
            '$song/Unsorted/sub.rpp': project(const []),
          },
        ),
      );

      expect(files(plan), contains(startsWith('move $song/Unsorted/sub.rpp')));
    });

    test('a project in the Unsorted folder of a title too high is moved', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          titles: {'band/song'},
          projects: {
            '$song/a.rpp': project([r'..\..\Song\Unsorted\sub.rpp']),
            'Band/Song/Unsorted/sub.rpp': project(const []),
          },
        ),
      );

      expect(files(plan), contains(startsWith('move Band/Song/Unsorted/sub')));
    });

    test('creates the node file of a title without one', () {
      final plan = planFix(
        OrganizeTitle('Loose', 'Loose', [
          version('Loose/a.rpp', 'a'),
        ], level: 'song'),
        FixFacts(
          entries: [entry('Loose/a.rpp')],
          projects: {'Loose/a.rpp': project(const [])},
          target: entry('Loose', directory: true),
          targetNames: const {'a.rpp'},
        ),
      );

      expect('${plan.operations.first}', 'create title Loose');
      expect((plan.operations.first as CreateTitle).level, 'song');
    });

    test('a folder that is not a title is not a target', () {
      final plan = planFix(
        AttachVersions(song, 'Band/Other', [
          version('$song/a.rpp', 'a'),
        ], level: 'title'),
        facts(
          projects: {'$song/a.rpp': project(const [])},
          target: 'Band/Other',
          targetNames: {'notes.txt'},
        ),
      );

      expect(plan.operations, isEmpty);
      expect(plan.blocked.items[ReportKind.targetExists], [
        const ReportItem(song, 'Band/Other'),
      ]);
      expect(countPlan(plan), (moved: 0, copied: 0, rewritten: 0, blocked: 1));
    });

    test('an unreadable project blocks the whole fix', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(unreadable: {'$song/a.rpp': 'bad'}),
      );

      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single.detail,
        contains('$song/a.rpp (bad)'),
      );
    });

    test('a file named by a plugin state and not referenced stays', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/samples/hat.wav', '$song/x.wav'},
          projects: {
            '$song/a.rpp': project(['x.wav'], named: {'hat.wav', 'x.wav'}),
          },
        ),
      );

      expect(plan.blocked.items[ReportKind.referencedByPlugin], [
        const ReportItem('$song/samples/hat.wav', '$song/a.rpp'),
      ]);
      expect(
        files(plan).last,
        'move $song/x.wav -> $song/Versions/a/Media/x.wav',
      );
    });

    test('other files go flat into Assets, after the versions', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {
            '$song/score.pdf',
            '$song/notes/lyrics.txt',
            '$song/notes/deep/cover.png',
            '$song/Assets/old.txt',
            '$song/Media/readme.txt',
            '$song/Unsorted/x.txt',
            '$song/a.rpp-bak',
          },
          projects: {'$song/a.rpp': project([])},
        ),
      );

      expect(files(plan).where((f) => f.contains('Assets')), [
        'move $song/notes/deep/cover.png -> $song/Assets/cover.png',
        'move $song/notes/lyrics.txt -> $song/Assets/lyrics.txt',
        'move $song/score.pdf -> $song/Assets/score.pdf',
      ]);
      expect(
        plan.operations.whereType<CreateFolder>().map((o) => o.path),
        contains('$song/Assets'),
      );
      expect(plan.operations.last, isA<MoveFile>());
      expect(countPlan(plan).moved, 0);
    });

    test('an other file taking a taken name gets a numbered suffix', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          dirs: {'$song/Assets'},
          files: {
            '$song/Assets/ir.txt',
            '$song/ir.txt',
            '$song/x/ir.txt',
            '$song/x/ir (2).txt',
            '$song/y/ir.txt',
          },
          projects: {'$song/a.rpp': project([])},
        ),
      );

      expect(files(plan).where((f) => f.contains('Assets/')), [
        'move $song/ir.txt -> $song/Assets/ir (2).txt',
        'move $song/x/ir (2).txt -> $song/Assets/ir (2) (2).txt',
        'move $song/x/ir.txt -> $song/Assets/ir (3).txt',
        'move $song/y/ir.txt -> $song/Assets/ir (4).txt',
      ]);
      expect(
        plan.operations.whereType<CreateFolder>().map((o) => o.path),
        isNot(contains('$song/Assets')),
      );
    });

    test('an other file named by a project or referenced stays', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/hall.ir', '$song/free.txt', '$song/kit.sf2'},
          projects: {
            '$song/a.rpp': project(['kit.sf2'], named: {'hall.ir'}),
          },
        ),
      );

      expect(plan.blocked.items[ReportKind.referencedByPlugin], [
        const ReportItem('$song/hall.ir', '$song/a.rpp'),
      ]);
      expect(files(plan).where((f) => f.contains('Assets')), [
        'move $song/free.txt -> $song/Assets/free.txt',
      ]);
    });

    test('a file named by a project of the title outside the fix stays and '
        'is reported once', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {
            '$song/ir.wav',
            '$song/hall.ir',
            '$song/score.pdf',
            '$song/notes/lyrics.txt',
          },
          projects: {'$song/a.rpp': project([])},
          others: {
            '$song/b.rpp': project([], named: {'ir.wav', 'hall.ir'}),
          },
        ),
      );

      expect(
        plan.blocked.items[ReportKind.referencedByPlugin],
        unorderedEquals([
          const ReportItem('$song/hall.ir', '$song/b.rpp'),
          const ReportItem('$song/ir.wav', '$song/b.rpp'),
        ]),
      );
      expect(files(plan).where((f) => f.contains('ir.wav')), isEmpty);
      expect(files(plan).where((f) => f.contains('Assets')), [
        'move $song/notes/lyrics.txt -> $song/Assets/lyrics.txt',
        'move $song/score.pdf -> $song/Assets/score.pdf',
      ]);
    });

    test('a file named by projects of the fix and outside it is reported '
        'once with both', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/hall.ir'},
          projects: {
            '$song/a.rpp': project([], named: {'hall.ir'}),
          },
          others: {
            '$song/b.rpp': project([], named: {'hall.ir'}),
          },
        ),
      );

      expect(plan.blocked.items[ReportKind.referencedByPlugin], [
        const ReportItem('$song/hall.ir', '$song/a.rpp\n$song/b.rpp'),
      ]);
    });

    test('an other file a read project outside the fix references stays, '
        'without index entry', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/kit.sf2', '$song/free.txt'},
          projects: {'$song/a.rpp': project([])},
          others: {
            '$song/b.rpp': project(['kit.sf2']),
          },
        ),
      );

      expect(files(plan).where((f) => f.contains('Assets')), [
        'move $song/free.txt -> $song/Assets/free.txt',
      ]);
      expect(
        plan.blocked.items.values.expand((l) => l).map((i) => i.path),
        isNot(contains('$song/kit.sf2')),
      );
    });

    test('an other file a project outside the fix in a subfolder references '
        'and the index knows is reported', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/kit.sf2'},
          projects: {'$song/a.rpp': project([])},
          others: {
            '$song/Old/b.rpp': project([r'..\kit.sf2']),
          },
        ),
        usage: {
          '$song/kit.sf2': ['$song/Old/b.rpp'],
        },
      );

      expect(files(plan).where((f) => f.contains('kit.sf2')), isEmpty);
      expect(plan.blocked.items[ReportKind.referencedByProject], [
        const ReportItem('$song/kit.sf2', '$song/Old/b.rpp'),
      ]);
    });

    test('a file of the root named by a project outside the fix in a '
        'subfolder stays and is reported once', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/hall.ir'},
          projects: {'$song/a.rpp': project([])},
          others: {
            '$song/Old/b.rpp': project([], named: {'hall.ir'}),
          },
        ),
      );

      expect(files(plan).where((f) => f.contains('hall.ir')), isEmpty);
      expect(plan.blocked.items[ReportKind.referencedByPlugin], [
        const ReportItem('$song/hall.ir', '$song/Old/b.rpp'),
      ]);
    });

    test('a file named in another case by a project outside the fix stays '
        'and is reported', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/ir.wav', '$song/hall.ir'},
          projects: {'$song/a.rpp': project([])},
          others: {
            '$song/b.rpp': project([], named: {'IR.WAV', 'HALL.IR'}),
          },
        ),
      );

      expect(files(plan).where((f) => f.contains('Assets')), isEmpty);
      expect(
        plan.blocked.items[ReportKind.referencedByPlugin],
        unorderedEquals([
          const ReportItem('$song/ir.wav', '$song/b.rpp'),
          const ReportItem('$song/hall.ir', '$song/b.rpp'),
        ]),
      );
    });

    test('a project outside the fix not read keeps its folder whole', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/free.txt'},
          projects: {'$song/a.rpp': project([])},
          othersUnreadable: {'$song/b.rpp': 'bad'},
        ),
      );

      expect(files(plan).where((f) => f.contains('Assets')), isEmpty);
    });

    test('a media only named by a take of another project is moved', () {
      // Take names are not searched (#296): `take.wav` is not in `named`.
      final plan = planFix(
        organize([
          version('$song/v1/a.rpp', 'Verse'),
          version('$song/b.rpp', 'b'),
        ]),
        facts(
          files: {'$song/v1/Media/take.wav'},
          projects: {'$song/v1/a.rpp': project([]), '$song/b.rpp': project([])},
        ),
      );

      expect(
        plan.blocked.items,
        isNot(contains(ReportKind.referencedByPlugin)),
      );
      expect(files(plan), [
        'move $song/v1 -> $song/Versions/Verse',
        'move $song/b.rpp -> $song/Versions/b/b.rpp',
      ]);
    });

    test('the other files follow a title folder moved', () {
      final plan = planFix(
        OrganizeTitle(song, 'Band/Album/New', [
          version('$song/v/a.rpp', 'v'),
        ], level: 'title'),
        facts(
          files: {'$song/v/notes.txt', '$song/a.txt'},
          projects: {'$song/v/a.rpp': project([])},
        ),
      );

      expect(files(plan).where((f) => f.contains('Assets/')), [
        'move Band/Album/New/a.txt -> Band/Album/New/Assets/a.txt',
        'move Band/Album/New/Versions/v/notes.txt -> Band/Album/New/Assets/notes.txt',
      ]);
    });

    test('no other file moves for a candidate above the title level', () {
      final plan = planFix(
        OrganizeTitle(
          song,
          'Band/Album/Song2',
          [version('$song/a.rpp', 'a')],
          level: 'title',
          titleFolder: false,
        ),
        facts(
          files: {'$song/score.pdf'},
          projects: {'$song/a.rpp': project([])},
        ),
      );

      expect(files(plan).where((f) => f.contains('Assets')), isEmpty);
    });

    test('an other file used by a project outside the fix stays', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/ir.txt', '$song/free.txt'},
          projects: {'$song/a.rpp': project([])},
        ),
        usage: {
          '$song/ir.txt': ['Band/Album/Other/o.rpp', '$song/a.rpp'],
        },
      );

      expect(plan.blocked.items[ReportKind.referencedByProject], [
        const ReportItem('$song/ir.txt', 'Band/Album/Other/o.rpp'),
      ]);
      expect(files(plan).where((f) => f.contains('Assets/')), [
        'move $song/free.txt -> $song/Assets/free.txt',
      ]);
    });

    test('no other file moves from beside or below an unread project', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {
            '$song/old/bad.rpp',
            '$song/old/ir.txt',
            '$song/old/deep/notes.txt',
            '$song/Backups/b.rpp',
            '$song/free.txt',
            '$song/Backups/b.txt',
          },
          projects: {'$song/a.rpp': project([])},
        ),
      );

      expect(files(plan).where((f) => f.contains('Assets/')), [
        'move $song/free.txt -> $song/Assets/free.txt',
      ]);
    });

    test('a file named Assets blocks the organization', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/assets', '$song/free.txt'},
          projects: {'$song/a.rpp': project([])},
        ),
      );

      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single.detail,
        'A file named Assets is in $song',
      );
    });

    test('a file named Versions blocks the organization', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/versions'},
          projects: {'$song/a.rpp': project([])},
        ),
      );

      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single.detail,
        'A file named Versions is in $song',
      );
    });

    test('a file named Versions blocks the move of its title', () {
      final plan = planFix(
        OrganizeTitle(song, 'Band/Other/Song', [
          version('$song/a.rpp', 'a'),
        ], level: 'title'),
        facts(
          files: {'$song/versions'},
          projects: {'$song/a.rpp': project([])},
        ),
      );

      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.fixFailed]!.single.detail,
        'A file named Versions is in $song',
      );
    });

    test('an Assets folder in another case is kept as it is', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          dirs: {'$song/assets'},
          files: {'$song/assets/ir.txt', '$song/ir.txt'},
          projects: {'$song/a.rpp': project([])},
        ),
      );

      expect(files(plan).where((f) => f.contains('/ir')), [
        'move $song/ir.txt -> $song/assets/ir (2).txt',
      ]);
      expect(
        plan.operations.whereType<CreateFolder>().map((o) => o.path),
        isNot(contains('$song/Assets')),
      );
    });

    test('an adopted version in place, record path set: no rewrite', () {
      final plan = planFix(
        organize([version('$song/Versions/v/v.rpp', 'v')]),
        facts(
          files: {'$song/Versions/v/Media/x.wav'},
          dirs: {'$song/Versions/v/Media', '$song/Versions/v/Renders'},
          projects: {
            '$song/Versions/v/v.rpp': project([r'Media\x.wav']),
          },
        ),
      );

      expect(plan.operations.map((op) => '$op'), [
        'version 01JADOPTED in $song: v',
      ]);
    });

    test('versions with the same label, organized once, planned again: '
        'they stay where they are (#297)', () {
      ProjectFacts adopted(String id) => ProjectFacts(
        const [],
        recordPath: const ['Media', ''],
        renderFile: 'Renders',
        versionId: VersionId(id),
      );
      const one = '$song/Versions/v1';
      const two = '$song/Versions/v1 (2)';
      List<String> planned(List<FixVersion> versions) => [
        for (final op in planFix(
          organize(versions),
          facts(
            dirs: {
              '$song/Versions',
              for (final dir in [one, two]) ...{
                dir,
                '$dir/Media',
                '$dir/Renders',
              },
            },
            projects: {
              '$one/v1.rpp': adopted('01JONE'),
              '$two/v1.rpp': adopted('01JTWO'),
            },
          ),
        ).operations)
          '$op',
      ];
      final first = version('$one/v1.rpp', 'v1');
      final second = version('$two/v1.rpp', 'v1');

      // Only their node file entries: nothing moved, renamed or created.
      const entries = [
        'version 01JONE in $song: v1',
        'version 01JTWO in $song: v1',
      ];
      expect(planned([first, second]), entries);
      expect(planned([second, first]), entries.reversed);
    });

    test('a variant in another case stays where it is (#297)', () {
      final plan = planFix(
        organize([version('$song/Versions/V1 (2)/a.rpp', 'v1')]),
        facts(
          dirs: {'$song/Versions', '$song/Versions/V1 (2)'},
          projects: {'$song/Versions/V1 (2)/a.rpp': project(const [])},
        ),
      );

      expect(files(plan), isEmpty);
      expect(plan.blocked.items[ReportKind.fileRenamed], isNull);
    });

    test('a variant of another label is moved (#297)', () {
      for (final name in ['v10 (2)', 'v1x (2)']) {
        final plan = planFix(
          organize([version('$song/Versions/$name/a.rpp', 'v1')]),
          facts(
            dirs: {'$song/Versions', '$song/Versions/$name'},
            projects: {'$song/Versions/$name/a.rpp': project(const [])},
          ),
        );

        expect(files(plan), [
          'move $song/Versions/$name -> $song/Versions/v1',
        ], reason: name);
      }
    });

    test('a folder is a variant of the proposed one only as written by '
        'the plan (#297)', () {
      for (final name in ['v1 (1)', 'v1 (02)', 'v1 (+2)', 'v1 ()', 'v1 (2)x']) {
        final plan = planFix(
          organize([version('$song/Versions/$name/a.rpp', 'v1')]),
          facts(
            dirs: {'$song/Versions', '$song/Versions/$name'},
            projects: {'$song/Versions/$name/a.rpp': project(const [])},
          ),
        );

        expect(files(plan), [
          'move $song/Versions/$name -> $song/Versions/v1',
        ], reason: name);
      }
    });

    group('name of a version folder on a clash (#303)', () {
      const versions = '$song/Versions';
      FixVersion owned(
        String source,
        String folder,
        String? name, {
        String? ownerName,
      }) => FixVersion(
        source,
        folder: folder,
        label: folder,
        owner: name == null ? null : MemberId(name),
        ownerName: name == null ? null : ownerName ?? name,
      );

      MediaPlan planned(
        List<FixVersion> list, {
        Set<String> dirs = const {},
        Set<String> files = const {},
      }) => planFix(
        organize(list),
        facts(
          files: files,
          dirs: {if (dirs.isNotEmpty) versions, ...dirs},
          projects: {for (final v in list) v.source: project(const [])},
        ),
      );

      test('two versions of the same label, two owners: the second one is '
          'named after its member', () {
        final plan = planned([
          owned('$song/a.rpp', 'v1', 'ferier'),
          owned('$song/b.rpp', 'v1', 'bebR'),
        ]);

        expect(files(plan), [
          'move $song/a.rpp -> $versions/v1/a.rpp',
          'move $song/b.rpp -> $versions/v1 - bebR/b.rpp',
        ]);
      });

      test('then the (n) variant, never a member and (n)', () {
        final plan = planned([
          owned('$song/a.rpp', 'v1', 'bebR'),
          owned('$song/b.rpp', 'v1', 'bebR'),
          owned('$song/c.rpp', 'v1', 'bebR'),
          owned('$song/d.rpp', 'v1', 'bebR'),
        ]);

        expect(files(plan), [
          'move $song/a.rpp -> $versions/v1/a.rpp',
          'move $song/b.rpp -> $versions/v1 - bebR/b.rpp',
          'move $song/c.rpp -> $versions/v1 (2)/c.rpp',
          'move $song/d.rpp -> $versions/v1 (3)/d.rpp',
        ]);
      });

      test('without owner, the (n) variant as before', () {
        final plan = planned([
          owned('$song/a.rpp', 'v1', null),
          owned('$song/b.rpp', 'v1', null),
        ]);

        expect(files(plan), [
          'move $song/a.rpp -> $versions/v1/a.rpp',
          'move $song/b.rpp -> $versions/v1 (2)/b.rpp',
        ]);
      });

      test('a folder already there is never reused nor touched', () {
        final plan = planned(
          [owned('$song/a.rpp', 'v1', 'bebR')],
          dirs: {'$versions/v1', '$versions/v1/Media'},
        );

        expect(files(plan), ['move $song/a.rpp -> $versions/v1 - bebR/a.rpp']);
        for (final op in plan.operations) {
          switch (op) {
            case MoveFile(:final from, :final to):
              expect(from, isNot(startsWith('$versions/v1/')));
              expect(to, isNot(startsWith('$versions/v1/')));
            case CopyFile(:final to):
            case CreateFolder(path: final to):
              expect(to, isNot(startsWith('$versions/v1/')));
            default:
          }
        }
      });

      test('both names taken, in any case: the (n) variant', () {
        final plan = planned(
          [owned('$song/a.rpp', 'v1', 'bebR')],
          dirs: {'$versions/V1', '$versions/v1 - BEBR'},
        );

        expect(files(plan), ['move $song/a.rpp -> $versions/v1 (2)/a.rpp']);
      });

      test('a file of the same name in Versions is never reused', () {
        final plan = planned(
          [owned('$song/a.rpp', 'v1', 'bebR')],
          dirs: {'$versions/v1'},
          files: {'$versions/v1 - bebR'},
        );

        // The file itself goes to Assets (an other file): never a target.
        expect(files(plan).first, 'move $song/a.rpp -> $versions/v1 (2)/a.rpp');
        expect(
          files(plan).where((f) => f.endsWith('-> $versions/v1 - bebR')),
          isEmpty,
        );
        expect(
          files(plan).where((f) => f.contains('-> $versions/v1 - bebR/')),
          isEmpty,
        );
      });

      test('a reserved name gets (n), not the member', () {
        for (final name in ['Media', 'renders', 'Backups', 'Versions']) {
          final plan = planned([
            owned('$song/a.rpp', name, 'bebR'),
            owned('$song/b.rpp', name, 'ferier'),
          ]);

          expect(files(plan), [
            'move $song/a.rpp -> $versions/$name (2)/a.rpp',
            'move $song/b.rpp -> $versions/$name (3)/b.rpp',
          ], reason: name);
        }
      });

      test('the member name is made valid; unusable, the (n) variant', () {
        final plan = planned([
          owned('$song/a.rpp', 'v1', 'x'),
          owned('$song/b.rpp', 'v1', 'y', ownerName: 'a/b:c'),
          owned('$song/c.rpp', 'v1', 'z', ownerName: '..'),
          owned('$song/d.rpp', 'v1', 'w', ownerName: ' Sam. '),
        ]);

        expect(files(plan), [
          'move $song/a.rpp -> $versions/v1/a.rpp',
          'move $song/b.rpp -> $versions/v1 - a_b_c/b.rpp',
          'move $song/c.rpp -> $versions/v1 (2)/c.rpp',
          'move $song/d.rpp -> $versions/v1 - Sam/d.rpp',
        ]);
      });

      test('no two versions get the same folder, whatever the case and the '
          'order, and none an existing one', () {
        final owners = <(String?, String?)>[
          ('bebR', 'bebR'),
          ('BEBR', 'bebR'),
          ('ferier', 'ferier'),
          (null, null),
          ('bebR', 'bebR'),
          ('ferier', 'ferier'),
        ];
        const existing = {'v1', 'V1 - FERIER', 'v1 (3)'};
        for (var shift = 0; shift < owners.length; shift++) {
          final order = [...owners.skip(shift), ...owners.take(shift)];
          final plan = planned(
            [
              for (final (i, (name, shown)) in order.indexed)
                owned(
                  '$song/p$i.rpp',
                  i.isEven ? 'v1' : 'V1',
                  name,
                  ownerName: shown,
                ),
            ],
            dirs: {for (final d in existing) '$versions/$d'},
          );
          final targets = [
            for (final op in plan.operations)
              if (op is MoveFile && op.role == FileRole.project)
                op.to.substring(0, op.to.lastIndexOf('/')).toLowerCase(),
          ];

          expect(targets, hasLength(order.length), reason: '$order');
          expect(targets.toSet(), hasLength(targets.length), reason: '$order');
          for (final d in existing) {
            expect(
              targets,
              isNot(contains('$versions/$d'.toLowerCase())),
              reason: '$order',
            );
          }
        }
      });

      FixVersion inFolder(String name, String? member, {String? ownerName}) =>
          owned('$versions/$name/a.rpp', 'v1', member, ownerName: ownerName);
      MediaPlan plannedIn(String name, String? member, {String? ownerName}) =>
          planFix(
            organize([inFolder(name, member, ownerName: ownerName)]),
            facts(
              dirs: {versions, '$versions/$name'},
              projects: {'$versions/$name/a.rpp': project(const [])},
            ),
          );

      test('a version stays in <folder> - <its member>, in any case', () {
        for (final name in ['v1 - bebR', 'V1 - BEBR']) {
          final plan = plannedIn(name, 'bebR');

          expect(files(plan), isEmpty, reason: name);
          expect(plan.blocked.items[ReportKind.fileRenamed], isNull);
        }
      });

      test('a version does not stay in the folder of another member', () {
        final plan = plannedIn('v1 - bebR', 'ferier');

        expect(files(plan), ['move $versions/v1 - bebR -> $versions/v1']);
      });

      test('a version without owner does not stay in a member folder', () {
        final plan = plannedIn('v1 - bebR', null);

        expect(files(plan), ['move $versions/v1 - bebR -> $versions/v1']);
      });

      test('<folder> - <member> (n) is not its folder', () {
        for (final name in ['v1 - bebR (2)', 'v1 - bebR (3)']) {
          final plan = plannedIn(name, 'bebR');

          expect(files(plan), [
            'move $versions/$name -> $versions/v1',
          ], reason: name);
        }
      });

      test('a member suffix is not a folder of a reserved name', () {
        final plan = planFix(
          organize([owned('$versions/Media - bebR/a.rpp', 'Media', 'bebR')]),
          facts(
            dirs: {versions, '$versions/Media - bebR'},
            projects: {'$versions/Media - bebR/a.rpp': project(const [])},
          ),
        );

        expect(files(plan), [
          'move $versions/Media - bebR -> $versions/Media (2)',
        ]);
      });

      test('organized twice, versions of the same label stay where they '
          'are', () {
        const one = '$versions/v1';
        const two = '$versions/v1 - bebR';
        List<String> planAgain(List<FixVersion> list) => files(
          planFix(
            organize(list),
            facts(
              dirs: {versions, one, two},
              projects: {
                '$one/a.rpp': project(const []),
                '$two/b.rpp': project(const []),
              },
            ),
          ),
        );
        final a = owned('$one/a.rpp', 'v1', 'ferier');
        final b = owned('$two/b.rpp', 'v1', 'bebR');

        expect(planAgain([a, b]), isEmpty);
        expect(planAgain([b, a]), isEmpty);
      });
    });

    group('render folder and backups (#263)', () {
      /// Render folder and pattern written by each project rewrite of
      /// [plan], by path.
      Map<String, List<String>> renders(MediaPlan plan) => {
        for (final op in plan.operations)
          if (op is RewriteProject)
            op.path: [...?op.renderFile, ...?op.renderPattern],
      };

      test('the render folder is set to Renders unless it lies there, '
          r'with the pattern $project when it has none', () {
        final plan = planFix(
          organize([
            version('$song/a.rpp', 'a'),
            version('$song/b.rpp', 'b'),
            version('$song/c.rpp', 'c'),
            version('$song/d.rpp', 'd'),
            version('$song/e.rpp', 'e'),
          ]),
          facts(
            projects: {
              // No pattern.
              '$song/a.rpp': project(const [], render: ''),
              // In Renders: kept, its empty pattern too.
              '$song/b.rpp': project(
                const [],
                render: r'Renders\Mix.mp3',
                pattern: '',
              ),
              // A pattern: kept.
              '$song/c.rpp': project(
                const [],
                render: r'D:\Export',
                pattern: r'mix-$region',
              ),
              // An empty pattern.
              '$song/d.rpp': project(const [], render: null, pattern: ''),
              '$song/e.rpp': project(const [], render: r'.\renders'),
            },
          ),
        );

        expect(renders(plan), {
          '$song/Versions/a/a.rpp': ['Renders', r'$project'],
          '$song/Versions/b/b.rpp': <String>[],
          '$song/Versions/c/c.rpp': ['Renders'],
          '$song/Versions/d/d.rpp': ['Renders', r'$project'],
          '$song/Versions/e/e.rpp': <String>[],
        });
      });

      test('in place, the render folder is set too', () {
        final plan = planFix(
          OrganizeVersionMedia(version('$song/Versions/v/v.rpp', 'v')),
          facts(
            root: '$song/Versions/v',
            dirs: {'$song/Versions/v/Media', '$song/Versions/v/Renders'},
            projects: {'$song/Versions/v/v.rpp': project(const [], render: '')},
          ),
        );

        expect(plan.operations.map((op) => '$op'), [
          'rewrite $song/Versions/v/v.rpp, RENDER_FILE Renders, '
              r'RENDER_PATTERN $project',
        ]);
      });

      test('the backups of a project moved alone follow it', () {
        final plan = planFix(
          organize([version('$song/a.rpp', 'a')]),
          facts(
            files: {
              '$song/a.rpp-bak',
              '$song/A-2024-01-02_1230.RPP-BAK',
              '$song/a-2024-01-02_123045.rpp-bak',
              // Not a backup of this project.
              '$song/b.rpp-bak',
              '$song/a-old.rpp-bak',
              '$song/a-2024-01-02_1230 (1).rpp-bak',
              // Only its backups, and a system file.
              '$song/auto-save/a-2024-01-02_1230.rpp-bak',
              '$song/auto-save/desktop.ini',
              // Mixed: not moved with the project (a leftover).
              '$song/Backups/a-2024-01-02_1230.rpp-bak',
              '$song/Backups/b-2024-01-02_1230.rpp-bak',
              '$song/nested/x/a.rpp-bak',
              // A file, even a system one: its folder is a leftover moved,
              // never removed.
              '$song/empty/desktop.ini',
            },
            dirs: {
              '$song/auto-save',
              '$song/Backups',
              '$song/nested',
              '$song/nested/x',
              '$song/empty',
            },
            projects: {'$song/a.rpp': project(const [])},
          ),
        );

        expect(files(plan), [
          'move $song/a.rpp -> $song/Versions/a/a.rpp',
          'move $song/A-2024-01-02_1230.RPP-BAK '
              '-> $song/Versions/a/A-2024-01-02_1230.RPP-BAK',
          'move $song/a-2024-01-02_123045.rpp-bak '
              '-> $song/Versions/a/a-2024-01-02_123045.rpp-bak',
          'move $song/a.rpp-bak -> $song/Versions/a/a.rpp-bak',
          'move $song/auto-save -> $song/Versions/a/auto-save',
          // The others are leftovers (#304).
          'move $song/Backups -> $song/Unsorted/Backups',
          'move $song/a-2024-01-02_1230 (1).rpp-bak '
              '-> $song/Unsorted/a-2024-01-02_1230 (1).rpp-bak',
          'move $song/a-old.rpp-bak -> $song/Unsorted/a-old.rpp-bak',
          'move $song/b.rpp-bak -> $song/Unsorted/b.rpp-bak',
          'move $song/empty -> $song/Unsorted/empty',
          'move $song/nested -> $song/Unsorted/nested',
        ]);
        expect(
          plan.operations
              .whereType<MoveFile>()
              .where((op) => op.role == FileRole.backup)
              .length,
          4,
        );
      });

      test('a reserved or excluded folder is never a backup folder', () {
        final plan = planFix(
          organize([version('$song/a.rpp', 'a')]),
          facts(
            files: {
              '$song/Renders/a.rpp-bak',
              '$song/.trash/a.rpp-bak',
              '$song/backups/a-2024-01-02_1230.rpp-bak',
            },
            dirs: {'$song/Renders', '$song/.trash', '$song/backups'},
            projects: {'$song/a.rpp': project(const [])},
          ),
        );

        // But REAPER's own backup folder, in any case.
        expect(files(plan), [
          'move $song/a.rpp -> $song/Versions/a/a.rpp',
          'move $song/backups -> $song/Versions/a/backups',
          // A leftover (#304).
          'move $song/Renders -> $song/Unsorted/Renders',
        ]);
      });

      test('a project moving with its folder takes its backups along', () {
        final plan = planFix(
          organize([version('$song/v1/a.rpp', 'Verse')]),
          facts(
            files: {'$song/v1/a.rpp-bak'},
            dirs: {'$song/v1'},
            projects: {'$song/v1/a.rpp': project(const [])},
          ),
        );

        expect(files(plan), ['move $song/v1 -> $song/Versions/Verse']);
      });

      test('a project moved to another title takes its backups', () {
        final plan = planFix(
          MoveProject(
            version('Loose/v1/v1.rpp', 'Take'),
            'Loose/v1/New',
            level: 'title',
          ),
          facts(
            root: 'Loose',
            files: {'Loose/v1/v1.rpp-bak', 'Loose/v1/other.txt'},
            projects: {'Loose/v1/v1.rpp': project(const [])},
          ),
        );

        expect(files(plan), [
          'move Loose/v1/v1.rpp -> Loose/v1/New/Versions/Take/v1.rpp',
          'move Loose/v1/v1.rpp-bak -> Loose/v1/New/Versions/Take/v1.rpp-bak',
        ]);
      });

      test('above the title level, an unlisted subfolder stays', () {
        final plan = planFix(
          OrganizeTitle(
            'Band',
            'Band/_Unassigned/a',
            [version('Band/a.rpp', 'a')],
            level: 'title',
            titleFolder: false,
          ),
          facts(
            root: 'Band',
            files: {'Band/a.rpp-bak'},
            dirs: {'Band/auto-save'},
            projects: {'Band/a.rpp': project(const [])},
          ),
        );

        expect(files(plan), [
          'move Band/a.rpp -> Band/_Unassigned/a/Versions/a/a.rpp',
          'move Band/a.rpp-bak -> Band/_Unassigned/a/Versions/a/a.rpp-bak',
        ]);
      });

      test('a folder holding the target title is not moved', () {
        final plan = planFix(
          OrganizeTitle(
            'Band',
            'Band/auto-save/T',
            [version('Band/a.rpp', 'a')],
            level: 'title',
            titleFolder: false,
          ),
          facts(
            root: 'Band',
            files: {'Band/auto-save/a.rpp-bak'},
            dirs: {'Band/auto-save'},
            projects: {'Band/a.rpp': project(const [])},
          ),
        );

        expect(files(plan), [
          'move Band/a.rpp -> Band/auto-save/T/Versions/a/a.rpp',
        ]);
      });
    });
  });

  group('gather', () {
    late MemoryStorage storage;

    setUp(() => storage = MemoryStorage());

    test('finds the titles holding an Unsorted folder on the way', () async {
      storage
        ..put('$song/.node.json', '{"nodeId":"${newUlid()}","level":"title"}')
        ..put(
          '$song/a.rpp',
          rpp([
            r'Unsorted\sub.rpp',
            r'..\Unsorted\o.rpp',
            r'..\Other\Unsorted\x.rpp',
          ]),
        )
        ..put('$song/Unsorted/sub.rpp', rpp(const []))
        // A level: not a title.
        ..put(
          'Band/Album/.node.json',
          '{"nodeId":"${newUlid()}","level":"album"}',
        )
        ..put('Band/Album/Unsorted/o.rpp', rpp(const []))
        // Unreadable node file: no title.
        ..put('Band/Album/Other/.node.json', 'not json')
        ..put('Band/Album/Other/Unsorted/x.rpp', rpp(const []));

      final gathered = await gatherFix(
        storage,
        OrganizeTitle(song, song, [
          version('$song/a.rpp', 'a'),
        ], level: 'title'),
      );

      expect(gathered.titles, {song.toLowerCase()});
    });

    test('reads each project once, one at a time, text not kept', () async {
      storage
        ..put('$song/a.rpp', rpp([r'audio\x.wav', r'.\sub.rpp']))
        ..put('$song/b.rpp', rpp([r'audio\x.wav', 'gone.wav']))
        ..put('$song/sub.rpp', rpp([r'audio\y.wav']))
        ..put('$song/sub.rpp-PROX', 'proxy')
        ..put('$song/audio/x.wav', 'x')
        ..put('Band/Album/Other/.node.json', '{}');

      final gathered = await gatherFix(
        storage,
        AttachVersions(song, 'Band/Album/Other', [
          version('$song/a.rpp', 'a'),
          version('$song/b.rpp', 'b'),
        ], level: 'title'),
      );

      expect(gathered.projects.keys, [
        '$song/a.rpp',
        '$song/b.rpp',
        '$song/sub.rpp',
      ]);
      expect(gathered.projects['$song/a.rpp']!.recordPath, ['audio-files', '']);
      expect(storage.reads, [...gathered.projects.keys]);
      expect(storage.maxOpenProjectReads, 1);
      expect(gathered.files.keys, [
        '$song/audio/x.wav',
        '$song/sub.rpp',
        '$song/sub.rpp-PROX',
      ]);
      expect(gathered.targetNames, {'.node.json'});
      expect(storage.listed, ['$song/**', 'Band/Album/Other/**']);
    });

    test('looks for the names of the other files in the projects', () async {
      storage.put('$song/a.rpp', '${rpp([])}hall.ir');
      storage.put('$song/hall.ir', 'ir');
      storage.put('$song/Assets/kept.ir', 'ir');

      final title = await gatherFix(
        storage,
        organize([version('$song/a.rpp', 'a')]),
      );
      expect(title.projects['$song/a.rpp']!.namedFiles, {'hall.ir'});

      final shallow = await gatherFix(
        storage,
        OrganizeTitle(
          song,
          song,
          [version('$song/a.rpp', 'a')],
          level: 'title',
          titleFolder: false,
        ),
      );
      expect(shallow.projects['$song/a.rpp']!.namedFiles, isEmpty);
    });

    test('reads no sibling project for the media of one version', () async {
      storage
        ..put('$song/.node.json', '{}')
        ..put('$song/Versions/v/v.rpp', rpp(['Media/a.wav']))
        ..put('$song/Versions/w/w.rpp', rpp([]))
        ..put('$song/Versions/x/x.rpp', rpp([]));

      final gathered = await gatherFix(
        storage,
        OrganizeVersionMedia(version('$song/Versions/v/v.rpp', 'v')),
      );

      expect(storage.reads, ['$song/Versions/v/v.rpp']);
      expect(gathered.targetIds, isEmpty);
      expect(gathered.targetNames, {'versions', '.node.json'});
      expect(gathered.targetVersions, '$song/Versions');
      expect(gathered.targetVersionNames, {'v', 'w', 'x'});
      expect(storage.listed, ['$song/Versions/v/**', song, '$song/Versions']);
    });

    test('stops at an unreadable or missing project', () async {
      storage.put('$song/a.rpp', rpp([]));
      final gathered = await gatherFix(
        storage,
        organize([
          version('$song/a.rpp', 'a'),
          version('$song/gone.rpp', 'gone'),
        ]),
      );
      expect(gathered.unreadable.keys, ['$song/gone.rpp']);
    });

    test('lists the root of a candidate above the title level only', () async {
      storage
        ..put('a.rpp', rpp([]))
        ..put('Deep/b.rpp', rpp([]));

      await gatherFix(
        storage,
        OrganizeTitle(
          '',
          'X/a',
          [version('a.rpp', 'a')],
          level: 'title',
          titleFolder: false,
        ),
      );

      expect(storage.listed, ['']);
    });
  });

  group('apply', () {
    late MemoryStorage storage;

    setUp(() => storage = MemoryStorage());

    Future<String> hash(String path) async =>
        base64.encode(await storage.read(path).expand((c) => c).toList());

    /// Every file but the projects and the node file: moved or copied,
    /// never lost.
    Set<String> contents() => {
      for (final MapEntry(:key, :value) in storage.files.entries)
        if (!isProjectFile(key) &&
            !key.startsWith('.migration/') &&
            !key.endsWith('.node.json'))
          utf8.decode(value.bytes),
    };

    final fix = organize([
      version('$song/a.rpp', 'a'),
      version('$song/b.rpp', 'b'),
    ]);

    void title() => storage
      ..put('$song/.node.json', '{"nodeId":"${newUlid()}","level":"title"}')
      ..put('$song/a.rpp', rpp([r'audio\x.wav', r'.\sub.rpp']))
      ..put('$song/b.rpp', rpp([r'audio\x.wav', r'old\bass.wav']))
      ..put('$song/sub.rpp', rpp([r'audio\y.wav'], record: 'Media'))
      ..put('$song/sub.rpp-PROX', 'proxy')
      ..put('$song/old/bass.wav', 'bass')
      ..put('$song/audio/x.wav', 'x')
      ..put('$song/audio/y.wav', 'y');

    test('reports what was done under its title, then its version', () async {
      title();
      final plan = planFix(fix, await gatherFix(storage, fix));

      final report = await applyPlan(storage, plan);

      final group = report.groups.single;
      expect(group.title, song);
      final [a, b] = group.versions;
      expect(
        [a.source, a.label, a.folder],
        ['$song/a.rpp', 'a', '$song/Versions/a'],
      );
      expect(b.folder, '$song/Versions/b');
      expect(a.report.items[ReportKind.mediaMoved], isNull);
      expect(b.report.items[ReportKind.mediaMoved], hasLength(2));
      expect(a.report.items[ReportKind.mediaCopied], hasLength(2));
      expect(a.report.items[ReportKind.mediaNormalized], [
        const ReportItem('$song/Versions/a/a.rpp'),
      ]);
      // The flat view still holds every line.
      expect(report.items[ReportKind.mediaNormalized], hasLength(2));
    });

    test('a plan without groups reports its lines together', () async {
      title();
      final plan = planFix(fix, await gatherFix(storage, fix));

      final report = await applyPlan(storage, (
        operations: plan.operations,
        blocked: const Report(),
      ));

      expect(report.groups, isEmpty);
      expect(report.items[ReportKind.mediaMoved], hasLength(2));
      expect(report.items[ReportKind.mediaNormalized], hasLength(2));
    });

    test('makes the operations in order, one project at a time', () async {
      title();
      final plan = planFix(fix, await gatherFix(storage, fix));
      storage.reads.clear();

      final report = await applyPlan(storage, plan);

      expect(report.items[ReportKind.mediaMoved], [
        const ReportItem('$song/Versions/b/Media/x.wav', '$song/audio/x.wav'),
        const ReportItem(
          '$song/Versions/b/Media/bass.wav',
          '$song/old/bass.wav',
        ),
      ]);
      // A project outside a media folder is a version: copied.
      expect(report.items[ReportKind.mediaCopied], [
        const ReportItem('$song/Versions/a/Media/x.wav', '$song/audio/x.wav'),
        const ReportItem('$song/Versions/a/Media/sub.rpp', '$song/sub.rpp'),
      ]);
      expect(report.items[ReportKind.mediaNormalized], [
        const ReportItem('$song/Versions/a/a.rpp'),
        const ReportItem('$song/Versions/b/b.rpp'),
      ]);
      // Each project read once: the subproject copied, each version, then
      // the copy, once every file is placed.
      expect(storage.reads.where(isProjectFile), [
        '$song/sub.rpp',
        '$song/Versions/a/a.rpp',
        '$song/Versions/b/b.rpp',
        '$song/Versions/a/Media/sub.rpp',
      ]);
      expect(storage.maxOpenProjectReads, 1);
      expect(storage.text('$song/Versions/a/Media/sub.rpp-PROX'), 'proxy');
      expect(
        RppProject.parse(storage.text('$song/Versions/a/Media/sub.rpp'))
            .mediaFiles,
        [r'..\..\..\audio\y.wav'],
      );
    });

    test(
      'other files are moved to Assets, the inventory check passes',
      () async {
        title();
        storage
          ..put('$song/score.pdf', 'score')
          ..put('$song/old/notes.txt', 'notes')
          ..put('$song/hall.ir', 'ir');
        final m = Migration.start(storage);
        await m.inventory.take(hash);

        final report = await applyFixes(m, [fix]);

        expect(report.items[ReportKind.fileMovedToAssets], [
          const ReportItem('$song/Assets/hall.ir', '$song/hall.ir'),
          const ReportItem('$song/Assets/notes.txt', '$song/old/notes.txt'),
          const ReportItem('$song/Assets/score.pdf', '$song/score.pdf'),
        ]);
        expect(storage.text('$song/Assets/score.pdf'), 'score');
        expect(storage.files, isNot(contains('$song/score.pdf')));
        expect(
          (await m.inventory.check(hash, locate: m.journal.locate)).isEmpty,
          isTrue,
        );
      },
    );

    test('a failure stops the fix: no file lost, all journaled', () async {
      // From 2: the first change is the start line of the fix.
      for (var k = 2; ; k++) {
        storage = MemoryStorage();
        title();
        storage
          ..put('$song/score.pdf', 'score')
          ..put('$song/misc/notes.txt', 'notes');
        final m = Migration.start(storage);
        await m.inventory.take(hash);
        storage.failAt = storage.changes + k;

        Report report;
        try {
          report = await applyFixes(m, [fix]);
        } on InjectedFailure {
          // The end line of the fix, after its last change.
          storage.failAt = null;
          expect(contents(), {'proxy', 'bass', 'x', 'y', 'score', 'notes'});
          expect(m.journal.unfinishedFix, isNotNull);
          break;
        }

        storage.failAt = null;
        // Every file is still somewhere: moved or copied, never lost.
        expect(contents(), {
          'proxy',
          'bass',
          'x',
          'y',
          'score',
          'notes',
        }, reason: 'change $k');
        expect(report.items.keys, contains(ReportKind.fixFailed));
        // Left to undo from the journal (#94), which records each change
        // before it is made.
        expect(m.journal.unfinishedFix, isNotNull, reason: 'change $k');
      }
    });

    test('reports the backups moved and sets the render folder', () async {
      storage
        ..put('$song/.node.json', '{"nodeId":"${newUlid()}","level":"title"}')
        ..put('$song/a.rpp', rpp(const []))
        ..put('$song/a.rpp-bak', 'backup')
        ..put('$song/Backups/a-2024-01-02_1230.rpp-bak', 'timed');
      final fix = organize([version('$song/a.rpp', 'a')]);

      final report = await applyPlan(
        storage,
        planFix(fix, await gatherFix(storage, fix)),
      );

      expect(report.items[ReportKind.backupMoved], [
        const ReportItem('$song/Versions/a/Backups', '$song/Backups'),
        const ReportItem('$song/Versions/a/a.rpp-bak', '$song/a.rpp-bak'),
      ]);
      expect(
        storage.text('$song/Versions/a/Backups/a-2024-01-02_1230.rpp-bak'),
        'timed',
      );
      final written = RppProject.parse(storage.text('$song/Versions/a/a.rpp'));
      expect(written.renderFile, 'Renders');
      expect(written.renderPattern, r'$project');
    });

    test('a project rewrite fails without writing it', () async {
      final plan = (
        operations: <MediaOperation>[
          const RewriteProject('$song/a.rpp', {}, recordPath: ['日本', '']),
        ],
        blocked: const Report(),
      );
      storage.files['$song/a.rpp'] = (
        bytes: latin1.encode('${rpp([])}é'),
        modified: DateTime(2026),
      );

      await expectLater(
        applyPlan(storage, plan),
        throwsA(
          isA<ProjectEncodingException>().having(
            (e) => '$e',
            'message',
            contains('($song/a.rpp)'),
          ),
        ),
      );
      expect(latin1.decode(storage.files['$song/a.rpp']!.bytes), endsWith('é'));
    });
  });
}
