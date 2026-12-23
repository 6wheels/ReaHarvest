import 'dart:convert';

import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

const folder = '.migration/s';

void main() {
  late MemoryStorage storage;
  late Inventory inventory;
  late MigrationJournal journal;
  late GuardedStorage guarded;
  final date = DateTime(2020, 1, 2, 3, 4, 5);

  Future<String> hash(String path) async => storage.text(path);

  Stream<List<int>> text(String s) => Stream.value(utf8.encode(s));

  List<Map<String, dynamic>> lines() => [
    for (final l in const LineSplitter().convert(
      storage.text('$folder/${MigrationJournal.fileName}'),
    ))
      jsonDecode(l) as Map<String, dynamic>,
  ];

  setUp(() async {
    storage = MemoryStorage()
      ..put('a.rpp', 'original', modified: date)
      ..put('notes.txt', 'n', modified: date);
    inventory = Inventory(storage, folder);
    await inventory.take(hash);
    journal = MigrationJournal(storage, folder);
    guarded = GuardedStorage(storage, inventory, journal);
  });

  test('requires a complete inventory', () {
    expect(
      () =>
          GuardedStorage(storage, Inventory(storage, '.migration/t'), journal),
      throwsStateError,
    );
  });

  test('journals, keeps originals and restores project dates', () async {
    await guarded.move('a.rpp', 'song/a.rpp');
    await guarded.write('song/a.rpp', text('rewritten'));
    await guarded.write('song/a.rpp', text('rewritten twice'));
    await guarded.write('new.txt', text('new'));
    await guarded.write('new.txt', text('new, rewritten'));
    await guarded.write('notes.txt', text('notes'));
    await guarded.createDirectory('empty');
    await guarded.setModified('notes.txt', date);

    expect(
      [for (final l in lines()) l['op']],
      [
        'createDir',
        'move',
        'rewrite',
        'rewrite',
        'create',
        'rewrite',
        'rewrite',
        'createDir',
      ],
    );
    // The folders a change creates are journaled before it (#304).
    expect(lines()[0], {'op': 'createDir', 'path': 'song'});
    expect(lines()[7], {'op': 'createDir', 'path': 'empty'});
    expect(lines()[1], {'op': 'move', 'from': 'a.rpp', 'to': 'song/a.rpp'});
    expect(lines()[2]['copy'], '$folder/originals/a.rpp');
    // Later rewrites, and those of a file the migration created, get a
    // copy of their own (outside a fix: fix 0).
    expect(lines()[3]['copy'], '$folder/fixes/0/song/a.rpp');
    expect(storage.text('$folder/fixes/0/song/a.rpp'), 'rewritten');
    expect(lines()[4], {'op': 'create', 'path': 'new.txt'});
    expect(storage.text(lines()[5]['copy'] as String), 'new');
    expect(lines()[6]['path'], 'notes.txt');
    // The first original only, under its inventory path.
    expect(storage.text('$folder/originals/a.rpp'), 'original');
    expect(storage.files.containsKey('$folder/originals/new.txt'), isFalse);
    // A rewritten project keeps its date (version date), and so do the
    // copies of a project.
    expect(storage.files['song/a.rpp']!.modified, date);
    expect(storage.files['$folder/originals/a.rpp']!.modified, date);
    expect(storage.files['$folder/fixes/0/song/a.rpp']!.modified, date);
    expect(await guarded.stat('empty'), isNotNull);
    expect(await guarded.list(''), isNotEmpty);
    expect(await utf8.decodeStream(guarded.read('new.txt')), 'new, rewritten');
    expect(journal.rewrittenAfter(0), {'song/a.rpp', 'new.txt', 'notes.txt'});
    expect(
      (await inventory.check(hash, locate: journal.locate)).isEmpty,
      isTrue,
    );
  });

  test('a rewrite line holds the digest of the bytes copied', () async {
    storage.reads.clear();
    await guarded.write('a.rpp', text('rewritten'));

    expect(lines().single, {
      'op': 'rewrite',
      'path': 'a.rpp',
      'modified': date.microsecondsSinceEpoch,
      'copy': '$folder/originals/a.rpp',
      // XXH3-64 of `original`, from another implementation.
      'size': 8,
      'hash': '9fa90f519f2da9f9',
    });
    // Computed on the way: the source read once, the copy never.
    expect(storage.reads, ['a.rpp']);
  });

  test('refuses deletion, and appends outside .migration', () async {
    await expectLater(guarded.delete('notes.txt'), throwsUnsupportedError);
    await expectLater(guarded.append('notes.txt', [1]), throwsUnsupportedError);
    await guarded.append('$folder/log.txt', [65]);
    expect(storage.text('$folder/log.txt'), 'A');
    expect(storage.text('notes.txt'), 'n');
  });

  test('journals an operation before making it', () async {
    storage.failAt = storage.changes + 2;
    await expectLater(
      guarded.move('a.rpp', 'b.rpp'),
      throwsA(isA<InjectedFailure>()),
    );
    expect(lines().single['op'], 'move');
    expect(storage.files.containsKey('a.rpp'), isTrue);
  });

  group('removal of an empty folder (#304)', () {
    test('is journaled before it is made', () async {
      storage.dirs.addAll({'old', 'old/sub'});
      await guarded.deleteEmptyDirectory('old/sub');
      await guarded.deleteEmptyDirectory('old');

      expect(lines(), [
        {'op': 'removeDir', 'path': 'old/sub'},
        {'op': 'removeDir', 'path': 'old'},
      ]);
      expect(storage.dirs, isNot(contains('old')));
    });

    test('a folder no longer empty is kept, nothing journaled', () async {
      storage.put('old/late.txt', 'added meanwhile');

      await expectLater(
        guarded.deleteEmptyDirectory('old'),
        throwsA(
          isA<FolderKept>()
              .having((e) => e.path, 'path', 'old')
              .having((e) => '$e', 'text', contains('Not empty')),
        ),
      );
      await expectLater(
        guarded.deleteEmptyDirectory('notes.txt'),
        throwsA(isA<FolderKept>()),
      );
      expect(storage.text('old/late.txt'), 'added meanwhile');
      expect(
        storage.files.containsKey('$folder/${MigrationJournal.fileName}'),
        isFalse,
      );
    });

    test('a removal refused after its line is kept as well', () async {
      storage.dirs.add('old');
      // 1: journal line; 2: the removal, refused (a file came meanwhile).
      storage.failAt = storage.changes + 2;

      await expectLater(
        guarded.deleteEmptyDirectory('old'),
        throwsA(isA<FolderKept>()),
      );
      expect(lines().single, {'op': 'removeDir', 'path': 'old'});
      expect(storage.dirs, contains('old'));
    });

    test('a missing folder is left as it is', () async {
      await guarded.deleteEmptyDirectory('gone');
      expect(
        storage.files.containsKey('$folder/${MigrationJournal.fileName}'),
        isFalse,
      );
    });

    test('a journal line that fails stops the removal', () async {
      storage.dirs.add('old');
      storage.failAt = storage.changes + 1;

      await expectLater(
        guarded.deleteEmptyDirectory('old'),
        throwsA(isA<InjectedFailure>()),
      );
      expect(storage.dirs, contains('old'));
    });
  });

  test('a failure before the write leaves the file as it was', () async {
    // 1: copy of the original; 2: journal line.
    for (final k in [1, 2]) {
      storage.failAt = storage.changes + k;
      await expectLater(
        guarded.write('a.rpp', text('x')),
        throwsA(isA<InjectedFailure>()),
      );
      storage.failAt = null;
      expect(storage.text('a.rpp'), 'original');
    }
  });
}
