import 'dart:convert';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'media_plan_test.dart' show facts, organize, project, rpp, song, version;
import 'memory_storage.dart';
import 'migration_batch_test.dart' show Reporter;

/// The leftovers of the folders emptied by a fix (SPEC §3.2, §5.8 steps 3
/// to 5, #304): their plan, their cleaning, its journal and its undo.
void main() {
  group('plan', () {
    /// The operations of [plan] cleaning the title: `Unsorted/` created,
    /// leftovers moved, folders removed.
    List<String> cleaning(MediaPlan plan) => [
      for (final op in plan.operations)
        if (op is RemoveFolder ||
            (op is MoveFile && op.role == FileRole.leftover) ||
            (op is CreateFolder && op.path.toLowerCase().endsWith('/unsorted')))
          '$op',
    ];

    test('organizing a title moves them into Unsorted and removes the '
        'empty folders', () {
      final plan = planFix(
        organize([version('$song/Drafting/m/v1/x.rpp', 'v1')]),
        facts(
          files: {
            '$song/Drafting/m/v1/x.reapeaks',
            '$song/Drafting/m/v1/take.wav',
            '$song/p.reapeaks',
            '$song/Versions/y.reapeaks',
            '$song/Thumbs.db',
          },
          dirs: {
            '$song/Drafting',
            '$song/Drafting/m',
            '$song/Drafting/m/v1',
            '$song/Empty',
            '$song/Empty/inner',
            '$song/Versions',
            '$song/Versions/stray',
          },
          projects: {'$song/Drafting/m/v1/x.rpp': project(const [])},
        ),
      );

      expect(cleaning(plan), [
        'create $song/Unsorted/',
        'move $song/Drafting -> $song/Unsorted/Drafting',
        'remove $song/Empty/inner/',
        'remove $song/Empty/',
        'remove $song/Versions/stray/',
        'move $song/Versions/y.reapeaks -> $song/Unsorted/y.reapeaks',
        'move $song/p.reapeaks -> $song/Unsorted/p.reapeaks',
      ]);
      // After every other operation.
      expect(plan.operations.last, isA<MoveFile>());
    });

    test('what a project uses or names, and a project left, stay', () {
      final plan = planFix(
        organize([
          version('$song/Versions/v1/v1.rpp', 'v1'),
          version('$song/Old/o.rpp', 'o'),
        ]),
        facts(
          files: {
            '$song/shared/s.wav',
            '$song/ir/hall.wav',
            '$song/docs/score.pdf',
            '$song/Old/o.reapeaks',
            '$song/desktop.ini',
            '$song/p.reapeaks',
          },
          dirs: {
            '$song/shared',
            '$song/ir',
            '$song/docs',
            '$song/Old',
            '$song/Versions',
            '$song/Versions/v1',
          },
          projects: {
            '$song/Versions/v1/v1.rpp': project(
              [r'..\..\shared\s.wav'],
              named: {'hall.wav'},
            ),
            // A missing media: left as it is.
            '$song/Old/o.rpp': project(['gone.wav']),
          },
        ),
        usage: {
          '$song/shared/s.wav': ['Other/o.rpp'],
          '$song/docs/score.pdf': ['Other/o.rpp'],
        },
      );

      expect(cleaning(plan), [
        'create $song/Unsorted/',
        'move $song/p.reapeaks -> $song/Unsorted/p.reapeaks',
      ]);
    });

    test('a project left in the title folder keeps everything beside', () {
      final plan = planFix(
        organize([version('$song/o.rpp', 'o')]),
        facts(
          files: {'$song/o.reapeaks'},
          dirs: {'$song/Empty'},
          projects: {
            '$song/o.rpp': project(['gone.wav']),
          },
        ),
      );

      expect(cleaning(plan), isEmpty);
    });

    test('a name taken in Unsorted gets a free one', () {
      final plan = planFix(
        organize([version('$song/Versions/v1/v1.rpp', 'v1')]),
        facts(
          files: {
            '$song/p.reapeaks',
            '$song/Drafting/x.wav',
            '$song/unsorted/p.reapeaks',
            '$song/unsorted/Drafting/y.wav',
          },
          dirs: {
            '$song/Drafting',
            '$song/unsorted',
            '$song/unsorted/Drafting',
            '$song/Versions',
            '$song/Versions/v1',
          },
          projects: {'$song/Versions/v1/v1.rpp': project(const [])},
        ),
      );

      expect(cleaning(plan), [
        'move $song/Drafting -> $song/unsorted/Drafting (2)',
        'move $song/p.reapeaks -> $song/unsorted/p (2).reapeaks',
      ]);
    });

    test('an organized title with leftovers only: they alone change', () {
      final plan = planFix(
        organize([version('$song/Versions/v1/v1.rpp', 'v1')]),
        facts(
          files: {'$song/Versions/v1/Media/a.wav', '$song/x.reapeaks'},
          dirs: {
            '$song/Versions',
            '$song/Versions/v1',
            '$song/Versions/v1/Media',
            '$song/Versions/v1/Renders',
          },
          projects: {
            '$song/Versions/v1/v1.rpp': project([r'Media\a.wav']),
          },
        ),
      );

      // Its node entries are written only if they change.
      expect(
        [
          for (final op in plan.operations)
            if (op is! SetVersionEntries) '$op',
        ],
        [
          'create $song/Unsorted/',
          'move $song/x.reapeaks -> $song/Unsorted/x.reapeaks',
        ],
      );
      expect(countPlan(plan), (moved: 0, copied: 0, rewritten: 0, blocked: 0));
    });

    test('nothing is cleaned while a project of the title is not read, '
        'which is reported', () {
      // Neither listed with the others nor read: unknown.
      final unknown = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/Copy/a (1).rpp', '$song/p.reapeaks'},
          dirs: {'$song/Copy'},
          projects: {'$song/a.rpp': project(const [])},
        ),
      );
      // Read and failed.
      final unreadable = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {'$song/p.reapeaks'},
          dirs: {'$song/Copy'},
          projects: {'$song/a.rpp': project(const [])},
          othersUnreadable: {'$song/Copy/a (1).rpp': 'bad syntax'},
        ),
      );

      for (final plan in [unknown, unreadable]) {
        expect(cleaning(plan), isEmpty);
        expect(plan.blocked.items[ReportKind.leftoversKept], [
          const ReportItem(
            song,
            'A project of the title is not read: $song/Copy/a (1).rpp',
          ),
        ]);
        expect(countPlan(plan).blocked, 1);
      }
    });

    test('the other projects of the title keep what they use or name', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {
            '$song/Copy/a (1).reapeaks',
            '$song/takes/t.wav',
            '$song/ir/hall.wav',
            '$song/p.reapeaks',
          },
          dirs: {'$song/Copy', '$song/takes', '$song/ir'},
          projects: {'$song/a.rpp': project(const [])},
          others: {
            '$song/Copy/a (1).rpp': project(
              [r'..\takes\t.wav'],
              named: {'hall.wav'},
            ),
          },
        ),
      );

      expect(cleaning(plan), [
        'create $song/Unsorted/',
        'move $song/p.reapeaks -> $song/Unsorted/p.reapeaks',
      ]);
      expect(plan.blocked.items[ReportKind.leftoversKept], isNull);
    });

    test('a leftover file named by a project outside the fix stays and is '
        'reported', () {
      final plan = planFix(
        organize([version('$song/a.rpp', 'a')]),
        facts(
          files: {
            '$song/Copy/a (1).reapeaks',
            '$song/Old/ir.wav',
            '$song/p.reapeaks',
          },
          dirs: {'$song/Copy', '$song/Old', '$song/Empty'},
          projects: {'$song/a.rpp': project(const [])},
          others: {
            '$song/Copy/a (1).rpp': project(const [], named: {'ir.wav'}),
          },
        ),
      );

      expect(cleaning(plan), [
        'remove $song/Empty/',
        'create $song/Unsorted/',
        'move $song/p.reapeaks -> $song/Unsorted/p.reapeaks',
      ]);
      expect(plan.blocked.items[ReportKind.referencedByPlugin], [
        const ReportItem('$song/Old/ir.wav', '$song/Copy/a (1).rpp'),
      ]);
      expect(plan.blocked.items[ReportKind.leftoversKept], isNull);
    });

    test('the folder of a project left as it is stays whole', () {
      final plan = planFix(
        organize([
          version('$song/Old/o.rpp', 'o'),
          version('$song/Versions/v1/v1.rpp', 'v1'),
        ]),
        facts(
          files: {
            '$song/Old/o.reapeaks',
            '$song/Old/unused.wav',
            '$song/Old/sub/x.reapeaks',
          },
          dirs: {
            '$song/Old',
            '$song/Old/sub',
            '$song/Old/empty',
            '$song/Versions',
            '$song/Versions/v1',
          },
          projects: {
            // A missing media: the fix of this version is impossible.
            '$song/Old/o.rpp': project(['gone.wav']),
            '$song/Versions/v1/v1.rpp': project(const []),
          },
        ),
      );

      expect(plan.blocked.items[ReportKind.missingMedia], isNotNull);
      expect(cleaning(plan), isEmpty);
    });

    test('a file named Unsorted stops the moves, not the removals', () {
      final plan = planFix(
        organize([version('$song/Versions/v1/v1.rpp', 'v1')]),
        facts(
          files: {'$song/Unsorted', '$song/p.reapeaks'},
          dirs: {'$song/Empty', '$song/Versions', '$song/Versions/v1'},
          // Named by a plugin: it stays (else it goes to `Assets/`).
          projects: {
            '$song/Versions/v1/v1.rpp': project(const [], named: {'Unsorted'}),
          },
        ),
      );

      expect(cleaning(plan), ['remove $song/Empty/']);
      expect(plan.blocked.items[ReportKind.leftoversKept], [
        const ReportItem(song, 'A file named Unsorted is in $song'),
      ]);
    });

    test('attaching versions cleans their title folder', () {
      AttachVersions attach({String? source}) => AttachVersions(
        song,
        'Band/Album/Other',
        [version('$song/a.rpp', 'a')],
        level: 'title',
        sourceTitle: source,
      );
      final known = facts(
        files: {'$song/a.reapeaks'},
        projects: {'$song/a.rpp': project(const [])},
        target: 'Band/Album/Other',
        targetNames: {'.node.json'},
      );

      expect(cleaning(planFix(attach(source: song), known)), [
        'create $song/Unsorted/',
        'move $song/a.reapeaks -> $song/Unsorted/a.reapeaks',
      ]);
      // Not a title folder: left as it is.
      expect(cleaning(planFix(attach(), known)), isEmpty);
      expect(
        attach(source: song).withChoices(versions: [], force: true).sourceTitle,
        song,
      );
    });

    test('moving a project out cleans its title folder', () {
      final fix = MoveProject(
        version('$song/Drafting/x.rpp', 'x'),
        'Band/Album/Other',
        level: 'title',
        sourceTitle: song,
      );
      final plan = planFix(
        fix,
        facts(
          files: {'$song/p.reapeaks'},
          dirs: {'$song/Drafting'},
          projects: {'$song/Drafting/x.rpp': project(const [])},
        ),
      );

      expect(cleaning(plan), [
        'create $song/Unsorted/',
        'move $song/p.reapeaks -> $song/Unsorted/p.reapeaks',
      ]);
      expect(
        fix.withChoices(versions: fix.versions, force: false).sourceTitle,
        song,
      );
    });
  });

  group('apply and undo', () {
    late MemoryStorage storage;
    const other = 'Band/Album/Other';

    Future<String> hash(String path) async =>
        base64.encode(await storage.read(path).expand((c) => c).toList());

    String node(String id) =>
        '${jsonEncode(NodeFile(NodeId(id), 'title').toJson())}\n';

    /// The title of the hand validation (#304): a project deep in a member
    /// folder, with a peak file and an unreferenced take beside it, an empty
    /// folder, and a peak file at the root.
    void library() {
      storage = MemoryStorage()
        ..put('$song/.node.json', node('01JC0000000000000000000001'))
        ..put('$song/Drafting/m/v1/x.rpp', rpp(const []))
        ..put('$song/Drafting/m/v1/x.reapeaks', 'peaks')
        ..put('$song/Drafting/m/v1/take.wav', 'take')
        ..put('$song/p.reapeaks', 'root peaks')
        ..put('$other/.node.json', node('01JC0000000000000000000002'))
        ..put('$other/Versions/o/o.rpp', rpp(const [], record: 'Media'));
      storage.dirs.add('$song/Empty/inner');
      storage.dirs.add('$song/Empty');
    }

    final organizeIt = OrganizeTitle(song, song, [
      version('$song/Drafting/m/v1/x.rpp', 'v1'),
    ], level: 'title');
    final attachIt = AttachVersions(
      song,
      other,
      [version('$song/Drafting/m/v1/x.rpp', 'v1')],
      level: 'title',
      sourceTitle: song,
    );

    /// Every file, with its content, and every folder (ending with `/`),
    /// outside `.migration/`.
    Map<String, String> state() => {
      for (final MapEntry(:key, :value) in storage.files.entries)
        if (!key.startsWith('$migrationFolderName/'))
          key: utf8.decode(value.bytes),
      for (final d in storage.dirs)
        if (d != migrationFolderName && !d.startsWith('$migrationFolderName/'))
          '$d/': '',
    };

    Future<BatchResult> batch(MigrationFix fix, [Reporter? reporter]) =>
        runMigrationBatch(
          storage,
          [fix],
          usage: const {},
          hash: hash,
          reporter: reporter ?? Reporter(),
          now: DateTime(2026, 12, 20),
        );

    /// Undoes the last fix of the latest migration, then checks it.
    Future<Report> undo() async {
      final m = (await Migration.latest(storage))!;
      final report = await undoFix(storage, m, m.journal.lastFix!);
      final read = (await Migration.latest(storage))!;
      return report +
          await read.inventory.check(hash, locate: read.journal.locate);
    }

    setUp(library);

    for (final fix in [organizeIt, attachIt]) {
      test('a ${fix.kind} then its undo gives back the same tree, files '
          'and folders', () async {
        final before = state();

        final result = await batch(fix);

        expect(result.report.hasErrors, isFalse, reason: '${result.report}');
        expect(
          storage.files.keys,
          containsAll([
            '$song/Unsorted/Drafting/m/v1/x.reapeaks',
            '$song/Unsorted/Drafting/m/v1/take.wav',
            '$song/Unsorted/p.reapeaks',
            '$song/.node.json',
          ]),
        );
        // Only its reserved folders and its node file are left.
        expect(
          {
            for (final e in await storage.list(song))
              e.path.substring(song.length + 1),
          },
          {'.node.json', 'Unsorted', if (fix is OrganizeTitle) 'Versions'},
        );
        final items = result.report.items;
        expect(items[ReportKind.leftoverUnsorted]?.map((i) => i.path), [
          '$song/Unsorted/Drafting',
          '$song/Unsorted/p.reapeaks',
        ]);
        expect(items[ReportKind.folderRemoved], [
          const ReportItem('$song/Empty/inner'),
          const ReportItem('$song/Empty'),
        ]);

        final undone = await undo();

        expect(undone.hasErrors, isFalse, reason: '$undone');
        expect(state(), before);
      });
    }

    test('moving a project out of a title holding another one cleans it, '
        'what the other one uses kept', () async {
      storage
        ..put(
          '$song/Versions/v0/v0.rpp',
          rpp([r'..\..\takes\t.wav'], record: 'Media'),
        )
        ..put('$song/takes/t.wav', 'take used');
      final fix = MoveProject(
        version('$song/Drafting/m/v1/x.rpp', 'v1'),
        other,
        level: 'title',
        sourceTitle: song,
      );

      final result = await batch(fix);

      expect(result.report.hasErrors, isFalse, reason: '${result.report}');
      // Its folder moved with it: the folders above it, left empty, are
      // removed; the peak file at the root goes to `Unsorted/`.
      expect(storage.files, contains('$other/Versions/v1/x.rpp'));
      expect(storage.text('$song/Unsorted/p.reapeaks'), 'root peaks');
      expect(storage.dirs, isNot(contains('$song/Drafting')));
      expect(storage.text('$song/takes/t.wav'), 'take used');
      expect(storage.files, contains('$song/Versions/v0/v0.rpp'));
      expect(result.report.items[ReportKind.leftoversKept], isNull);

      // Undone: as it was.
      final undone = await undo();
      expect(undone.hasErrors, isFalse, reason: '$undone');
      expect(storage.files, contains('$song/Drafting/m/v1/x.rpp'));
      expect(storage.dirs, contains('$song/Empty/inner'));
    });

    test('a project of the title that cannot be read stops the cleaning, '
        'reported', () async {
      storage.put('$song/Versions/v0/v0.rpp', '<REAPER_PROJECT  <TRACK');
      final fix = MoveProject(
        version('$song/Drafting/m/v1/x.rpp', 'v1'),
        other,
        level: 'title',
        sourceTitle: song,
      );

      final result = await batch(fix);

      expect(result.report.hasErrors, isFalse, reason: '${result.report}');
      expect(storage.files, contains('$other/Versions/v1/x.rpp'));
      expect(storage.text('$song/p.reapeaks'), 'root peaks');
      expect(storage.dirs, contains('$song/Empty/inner'));
      expect(result.report.items[ReportKind.leftoversKept], [
        const ReportItem(
          song,
          'A project of the title is not read: $song/Versions/v0/v0.rpp',
        ),
      ]);
    });

    test('the other projects of the source title are read, a locked one '
        'kept as unreadable', () async {
      storage
        ..put('$song/Versions/v0/v0.rpp', rpp(const [], record: 'Media'))
        ..put('$song/Versions/v2/v2.rpp', rpp(const [], record: 'Media'))
        ..locked.add('$song/Versions/v2/v2.rpp');
      final progress = <(int, int)>[];

      final facts = await gatherFix(
        storage,
        MoveProject(
          version('$song/Drafting/m/v1/x.rpp', 'v1'),
          other,
          level: 'title',
          sourceTitle: song,
        ),
        onProgress: (done, known) => progress.add((done, known)),
      );

      expect(facts.others.keys, ['$song/Versions/v0/v0.rpp']);
      expect(facts.othersUnreadable.keys, ['$song/Versions/v2/v2.rpp']);
      expect(facts.othersUnreadable.values.single, contains('locked'));
      expect(progress.last, (3, 3));
    });

    test('a folder already gone is not counted as removed', () async {
      final report = await applyPlan(storage, (
        operations: const [
          RemoveFolder('$song/Gone'),
          RemoveFolder('$song/Empty/inner'),
        ],
        blocked: const Report(),
      ));

      expect(report.items[ReportKind.folderRemoved], [
        const ReportItem('$song/Empty/inner'),
      ]);
      expect(report.items[ReportKind.folderKept], isNull);
    });

    test(
      'an undo whose removal of a folder fails leaves it in place',
      () async {
        for (var k = 1; ; k++) {
          library();
          final before = state();
          await batch(organizeIt);
          final m = (await Migration.latest(storage))!;
          // The k-th change of the undo fails, once.
          storage.failAt = storage.changes + k;
          try {
            await undoFix(storage, m, m.journal.lastFix!);
          } on InjectedFailure {
            // Another change failed: not the case looked for.
          }
          final failed = storage.failed;
          storage
            ..failAt = null
            ..failed = null;
          if (failed == null) fail('No removal of a folder in the undo');
          if (!failed.startsWith('deleteEmptyDirectory')) continue;

          // The undo ended: the folder stays, every file is back.
          expect(await unfinishedFixIn(storage), isNull);
          final kept = failed.substring('deleteEmptyDirectory '.length);
          expect(storage.dirs, contains(kept));
          Map<String, String> files(Map<String, String> all) => {
            for (final MapEntry(:key, :value) in all.entries)
              if (!key.endsWith('/')) key: value,
          };
          expect(files(state()), files(before));
          break;
        }
      },
    );

    test('a folder no longer empty is kept, the fix goes on', () async {
      final m = Migration.start(storage, now: DateTime(2026, 12, 20));
      await m.inventory.take(hash);
      final number = await m.journal.startFix(organizeIt.kind, song);
      final plan = planFix(organizeIt, await gatherFix(m.storage, organizeIt));
      // Written by REAPER or a sync client after the plan.
      storage.put('$song/Empty/inner/late.txt', 'late');

      final report = await applyPlan(m.storage, plan);
      await m.journal.endFix(number, ok: true);

      expect(report.items[ReportKind.folderKept], [
        const ReportItem('$song/Empty/inner', 'Not empty'),
        const ReportItem('$song/Empty', 'Not empty'),
      ]);
      expect(storage.text('$song/Empty/inner/late.txt'), 'late');
      expect(storage.files, contains('$song/Unsorted/p.reapeaks'));
    });

    test('a removal refused when made is kept, the fix goes on', () async {
      for (var k = 1; ; k++) {
        library();
        final result = await batch(
          organizeIt,
          Reporter(
            onStep: (step) {
              if (step == 'fix 1/1') storage.failAt = storage.changes + k;
            },
          ),
        );
        if (storage.failed?.startsWith('deleteEmptyDirectory') != true) {
          continue;
        }

        expect(result.report.hasErrors, isFalse, reason: '${result.report}');
        // Its parent, holding it, is kept too.
        expect(result.report.items[ReportKind.folderKept]?.map((i) => i.path), [
          '$song/Empty/inner',
          '$song/Empty',
        ]);
        expect(storage.dirs, contains('$song/Empty/inner'));
        expect(await unfinishedFixIn(storage), isNull);
        break;
      }
    });

    test('the undo keeps a folder the fix created that is not empty', () async {
      await batch(organizeIt);
      storage.put('$song/Versions/v1/notes.txt', 'written since');

      await undo();

      expect(storage.text('$song/Drafting/m/v1/x.reapeaks'), 'peaks');
      expect(storage.files, contains('$song/Drafting/m/v1/x.rpp'));
      expect(storage.text('$song/Versions/v1/notes.txt'), 'written since');
      // Empty, it is removed.
      expect(storage.dirs, isNot(contains('$song/Unsorted')));
      expect(storage.dirs, contains('$song/Empty/inner'));
    });

    test('a resumed undo gives back the same tree', () async {
      for (var j = 1; ; j++) {
        library();
        final before = state();
        await batch(organizeIt);
        final m = (await Migration.latest(storage))!;
        final fix = m.journal.lastFix!;
        final failAt = storage.failAt = storage.changes + j;
        storage.failAfter = true;
        try {
          await undoFix(storage, m, fix);
        } on InjectedFailure {
          // Stopped.
        }
        final reached = storage.changes >= failAt;
        storage
          ..failAt = null
          ..failAfter = false
          ..failed = null;

        if (reached) {
          await undoFix(storage, (await Migration.latest(storage))!, fix);
        }

        expect(state(), before, reason: 'undo change $j');
        expect(await unfinishedFixIn(storage), isNull);
        if (!reached) break;
      }
    });
  });
}
