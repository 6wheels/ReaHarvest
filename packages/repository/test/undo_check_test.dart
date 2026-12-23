import 'dart:convert';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:reaharvest_repository/src/undo_check.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

const song = 'Band/Song';

/// Reporter calling [onOperation] after each operation of the fixes.
final class _FixReporter implements TaskReporter {
  _FixReporter(this.onOperation);

  final void Function() onOperation;
  var _fixing = false;

  @override
  void step(TaskStep step, {int? index, int? total, String? subject}) =>
      _fixing = step == TaskStep.fix;

  @override
  void progress(int done, int total) {
    if (_fixing) onOperation();
  }

  @override
  bool get isCancelled => false;

  @override
  Future<void> get whenCancelled => Future.any(const []);

  @override
  void log(String message, {bool warning = false}) {}
}

void main() {
  late MemoryStorage storage;
  late Migration migration;

  Future<String> hash(String path) async => storage.text(path);

  Stream<List<int>> text(String s) => Stream.value(utf8.encode(s));

  /// Every file outside `.migration/`, with its content and date.
  Map<String, (String, DateTime)> tree() => {
    for (final MapEntry(:key, :value) in storage.files.entries)
      if (!key.startsWith('$migrationFolderName/'))
        key: (utf8.decode(value.bytes), value.modified),
  };

  String journal() => '${migration.folder}/${MigrationJournal.fileName}';

  String original(String file) => '${migration.folder}/originals/$song/$file';

  Future<Report> undo() => undoUnfinishedFix(storage, hash: hash);

  /// An interrupted fix: a move, then the rewrite of two projects.
  Future<void> interruptedFix() async {
    await migration.journal.startFix('organizeTitle', song);
    await migration.storage.move('$song/audio/x.wav', '$song/Media/x.wav');
    await migration.storage.write('$song/a.rpp', text('new a'));
    await migration.storage.write('$song/b.rpp', text('new b'));
  }

  /// Runs the undo, refused before any change; returns its report.
  Future<Report> refusedUndo() async {
    final before = tree();
    final report = await undo();
    expect(tree(), before);
    expect(storage.text(journal()), isNot(contains('undoStart')));
    expect((await unfinishedFixIn(storage))?.path, isNotNull);
    return report;
  }

  setUp(() async {
    storage = MemoryStorage()
      ..put('$song/a.rpp', 'project a')
      ..put('$song/b.rpp', 'project b')
      ..put('$song/audio/x.wav', 'x')
      ..put('$song/notes.txt', 'notes', modified: DateTime(2020));
    migration = Migration.start(storage, now: DateTime(2026, 11, 13));
    await migration.inventory.take(hash);
  });

  test('two digests are equal by size and hash', () async {
    // XXH3 of `copied`, from another implementation, whatever the chunks.
    final digest = await ContentDigest.of(
      Stream.fromIterable([utf8.encode('cop'), utf8.encode('ied')]),
    );
    expect({digest, const ContentDigest(6, '1915fed881a2f33d')}, hasLength(1));
    expect(digest, isNot(const ContentDigest(7, '1915fed881a2f33d')));
    expect(digest, isNot(const ContentDigest(6, '9fa90f519f2da9f9')));
  });

  group('the undo is refused, then goes through once the copy is back:', () {
    for (final (damage, content) in [
      ('missing', null),
      ('truncated', 'proj'),
      ('of the same size, another content', 'project X'),
    ]) {
      test('copy $damage', () async {
        final before = tree();
        await interruptedFix();
        final copy = original('a.rpp');
        final sound = storage.files.remove(copy)!;
        if (content != null) storage.put(copy, content);

        final report = await refusedUndo();

        expect(report.items, {
          ReportKind.undoFailed: [const ReportItem(song)],
          ReportKind.undoCopyUnusable: [ReportItem('$song/a.rpp', copy)],
        });
        storage.files[copy] = sound;
        expect((await undo()).items.keys, [ReportKind.fixUndone]);
        expect(tree(), before);
      });
    }
  });

  test('every unusable copy is reported', () async {
    await interruptedFix();
    storage
      ..files.remove(original('a.rpp'))
      ..put(original('b.rpp'), '');

    final report = await refusedUndo();

    expect(report.items[ReportKind.undoCopyUnusable], [
      ReportItem('$song/a.rpp', original('a.rpp')),
      ReportItem('$song/b.rpp', original('b.rpp')),
    ]);
    await expectLater(
      undoFix(storage, migration, 1),
      throwsA(
        isA<UnusableCopies>().having(
          (e) => '$e',
          'text',
          allOf(contains(original('a.rpp')), contains(original('b.rpp'))),
        ),
      ),
    );
  });

  test('a copy that cannot be read is not reported as damaged', () async {
    await interruptedFix();
    storage.locked.add(original('a.rpp'));

    final report = await refusedUndo();

    expect(report.items.keys, [ReportKind.undoFailed]);
    expect(
      report.items[ReportKind.undoFailed]!.single.detail,
      contains('locked'),
    );
    storage.locked.clear();
    expect((await undo()).items.keys, [ReportKind.fixUndone]);
  });

  for (final field in ['path', 'copy', 'size', 'hash', 'modified']) {
    test('a rewrite line without $field refuses the undo', () async {
      await interruptedFix();
      storage.put(
        journal(),
        [
          for (final line in const LineSplitter().convert(
            storage.text(journal()),
          ))
            switch (jsonDecode(line)) {
              {'op': 'rewrite', 'path': '$song/a.rpp'} && final Map json =>
                '${jsonEncode({...json}..remove(field))}\n',
              _ => '$line\n',
            },
        ].join(),
      );

      final report = await refusedUndo();

      expect(report.items.keys, [ReportKind.undoFailed]);
      expect(
        report.items[ReportKind.undoFailed]!.single.detail,
        contains('Incomplete rewrite in the journal'),
      );
    });
  }

  test('a file rewritten twice: each copy against its own line', () async {
    final before = tree();
    await migration.journal.startFix('organizeTitle', song);
    await migration.storage.write('$song/a.rpp', text('first'));
    await migration.storage.write('$song/a.rpp', text('second'));
    final second = '${migration.folder}/fixes/1/$song/a.rpp';
    final sound = storage.files[second]!;
    // The content of the other copy, sound for the first line only.
    storage.put(second, 'project a');

    final report = await refusedUndo();

    expect(report.items[ReportKind.undoCopyUnusable], [
      ReportItem('$song/a.rpp', second),
    ]);
    storage.files[second] = sound;
    expect((await undo()).items.keys, [ReportKind.fixUndone]);
    expect(tree(), before);
  });

  test('a stale hash of the inventory does not refuse a sound copy', () async {
    // Changed since the inventory, its size and date kept (#332).
    storage.put(
      '$song/a.rpp',
      'project Z',
      modified: storage.files['$song/a.rpp']!.modified,
    );
    final before = tree();
    await interruptedFix();

    final report = await undo();

    expect(report.items[ReportKind.fixUndone], [const ReportItem(song)]);
    expect(report.items[ReportKind.undoFailed], isNull);
    expect(tree(), before);
  });

  test('an error of the check after an undo is thrown', () async {
    await interruptedFix();
    // Dated since, outside the fix: the check hashes it again.
    storage.put('$song/notes.txt', 'notes');

    await expectLater(
      undoUnfinishedFix(storage, hash: (_) async => throw StateError('hash')),
      throwsStateError,
    );
    expect(await unfinishedFixIn(storage), isNull);
  });

  test('a batch and an interrupted fix report the same refusal', () async {
    storage.put(
      '$song/a.rpp',
      '<REAPER_PROJECT 0.1 "7.0" 0\n  RECORD_PATH "audio" ""\n>\n',
    );
    final copies = <String>{};
    final result = await runMigrationBatch(
      storage,
      [
        const OrganizeTitle(song, song, [
          FixVersion('$song/a.rpp', folder: 'a', label: 'a'),
        ], level: 'title'),
      ],
      usage: const {},
      hash: hash,
      now: DateTime(2026, 11, 14),
      reporter: _FixReporter(() {
        copies.addAll(
          storage.files.keys.where((f) => f.contains('/originals/')),
        );
        if (copies.isEmpty) return;
        // The copy is damaged, then the fix fails.
        storage.put(copies.single, 'damaged');
        throw StateError('drive gone');
      }),
    );

    final refused = {
      ReportKind.undoFailed: [const ReportItem(song)],
      ReportKind.undoCopyUnusable: [
        ReportItem('$song/Versions/a/a.rpp', copies.single),
      ],
    };
    expect(result.report.items, {
      ReportKind.fixFailed: [const ReportItem(song, 'Bad state: drive gone')],
      ...refused,
    });
    expect((await undo()).items, refused);
  });

  test('a journal naming a path outside the library is not undone', () async {
    String line(Map<String, Object?> json) => '${jsonEncode(json)}\n';
    Map<String, Object?> rewrite(String path, String copy) => {
      'op': 'rewrite',
      'path': path,
      'modified': 0,
      'copy': copy,
      // XXH3 of `copied`.
      'size': 6,
      'hash': '1915fed881a2f33d',
    };
    final outside = '${migration.folder}/../../../out.rpp';
    final forged = <Map<String, Object?>>[
      {'op': 'move', 'from': '../out.rpp', 'to': '$song/a.rpp'},
      {'op': 'move', 'from': r'..\out.rpp', 'to': '$song/a.rpp'},
      {'op': 'move', 'from': 'C:/out.rpp', 'to': '$song/a.rpp'},
      {'op': 'move', 'from': '$song/b.rpp', 'to': '/out.rpp'},
      {'op': 'create', 'path': '$song/../../out.rpp'},
      rewrite('../out.rpp', original('a.rpp')),
      // A copy outside the migration folder.
      rewrite('$song/a.rpp', '$song/copied.rpp'),
      // One leaving the library through the migration folder.
      rewrite('$song/a.rpp', outside),
    ];
    storage
      ..put(original('a.rpp'), 'copied')
      ..put('$song/copied.rpp', 'copied')
      ..put(outside, 'copied');
    for (final op in forged) {
      storage.put(
        journal(),
        line({'op': 'fixStart', 'fix': 1, 'kind': 'k', 'path': 'x'}) + line(op),
      );

      final report = await refusedUndo();

      expect(report.items.keys, [ReportKind.undoFailed], reason: '$op');
      expect(
        report.items[ReportKind.undoFailed]!.single.detail,
        contains('outside the'),
        reason: '$op',
      );
    }
  });
}
