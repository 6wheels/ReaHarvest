import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

/// Test reporter: records the steps (`fix 1/2`), their subjects, the
/// progress (`2/3`), steps and progress in order in [events], and the log
/// lines (`I text` or `W text`); cancelled from the step [cancelAt] on;
/// [onStep] runs after each step is recorded.
final class Reporter implements TaskReporter {
  Reporter({this.cancelAt, this.onStep});

  final String? cancelAt;
  final void Function(String step)? onStep;
  final steps = <String>[];
  final subjects = <String>[];
  final progresses = <String>[];
  final events = <String>[];
  final logs = <String>[];
  final _cancelled = Completer<void>();

  /// Asks the operation to stop.
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  @override
  void step(TaskStep step, {int? index, int? total, String? subject}) {
    final label = index == null ? step.name : '${step.name} $index/$total';
    steps.add(label);
    events.add(label);
    if (subject != null) subjects.add(subject);
    if (label == cancelAt) cancel();
    onStep?.call(label);
  }

  @override
  void progress(int done, int total) {
    progresses.add('$done/$total');
    events.add('$done/$total');
  }

  @override
  bool get isCancelled => _cancelled.isCompleted;

  @override
  Future<void> get whenCancelled => _cancelled.future;

  @override
  void log(String message, {bool warning = false}) =>
      logs.add('${warning ? 'W' : 'I'} $message');
}

/// Isolate hasher: the size of the file (top-level, sendable).
Future<String> Function(String) sizeHasher(RepositoryStorage storage) =>
    (path) async => '${(await storage.stat(path))!.size}';

/// Isolate hasher that fails on every file.
Future<String> Function(String) failingHasher(RepositoryStorage storage) =>
    (path) async => throw StateError('No hash for $path');

/// A minimal project.
const project = '<REAPER_PROJECT 0.1 "7.0" 0\n  RECORD_PATH "Media" ""\n>\n';

/// Moves the title folder [name] (holding `<lowercase name>.rpp`) to
/// `New/<name>`.
OrganizeTitle move(String name) {
  final file = name.toLowerCase();
  return OrganizeTitle(name, 'New/$name', [
    FixVersion('$name/$file.rpp', folder: file, label: file),
  ], level: 'title');
}

void main() {
  late MemoryStorage storage;
  late List<String> hashed;

  /// Test hasher: the content itself, recording the paths hashed.
  Future<String> hash(String path) async {
    hashed.add(path);
    return storage.text(path);
  }

  Future<BatchResult> run(List<MigrationFix> fixes, Reporter reporter) =>
      runMigrationBatch(
        storage,
        fixes,
        usage: const {},
        hash: hash,
        reporter: reporter,
        now: DateTime(2026, 11, 12),
      );

  List<String> migrations() => [
    for (final d in storage.dirs)
      if (p.posix.dirname(d) == migrationFolderName) d,
  ];

  final moves = [move('One'), move('Two')];

  setUp(() {
    storage = MemoryStorage()
      ..put('One/one.rpp', project)
      ..put('Two/two.rpp', project)
      ..put('Live/Three/three.rpp', project);
    hashed = [];
  });

  test('runs the fixes between an inventory and its check', () async {
    final reporter = Reporter();

    final result = await run(moves, reporter);

    expect(result.cancelled, isFalse);
    expect(result.report.hasErrors, isFalse);
    expect(result.report.items[ReportKind.folderMoved], [
      const ReportItem('New/One', 'One'),
      const ReportItem('New/Two', 'Two'),
    ]);
    expect(result.knownPaths, ['New/One', 'New/Two']);
    expect(
      storage.files.keys,
      containsAll([
        'New/One/Versions/one/one.rpp',
        'New/Two/Versions/two/two.rpp',
      ]),
    );
    expect(reporter.steps, ['inventory', 'fix 1/2', 'fix 2/2', 'check']);
    // Each fix tells its title.
    expect(reporter.subjects, ['New/One', 'New/Two']);
    // The inventory and its check count the files, each fix its
    // operations, to the last one.
    final events = reporter.events;
    expect(events.take(4), ['inventory', '1/3', '2/3', '3/3']);
    expect(events.skip(events.length - 4), ['check', '1/3', '2/3', '3/3']);
    final complete = matches(r'^([1-9]\d*)/\1$');
    expect(events[events.indexOf('fix 1/2') + 1], startsWith('1/'));
    expect(events[events.indexOf('fix 2/2') + 1], startsWith('1/'));
    expect(events[events.indexOf('fix 2/2') - 1], complete);
    expect(events[events.indexOf('check') - 1], complete);
    expect(reporter.logs, [
      startsWith('I organizeTitle One -> New/One\n'),
      startsWith('I organizeTitle Two -> New/Two\n'),
      'I inventory checked, no file lost',
    ]);
    // One inventory for the batch: every file hashed once.
    expect(migrations(), ['.migration/2026-11-12_000000_000']);
    expect(
      hashed,
      unorderedEquals(['One/one.rpp', 'Two/two.rpp', 'Live/Three/three.rpp']),
    );
  });

  test('no fix: no inventory', () async {
    final reporter = Reporter();

    final result = await run(const [], reporter);

    expect(result.report.isEmpty, isTrue);
    expect(result.knownPaths, isEmpty);
    expect(reporter.steps, isEmpty);
    expect(storage.log, isEmpty);
  });

  test('a failed fix is reported and undone, the others go on', () async {
    final reporter = Reporter();

    final result = await run([move('Gone'), moves.first], reporter);

    expect(result.cancelled, isFalse);
    expect(result.report.items[ReportKind.fixFailed]!.single.path, 'Gone');
    expect(result.report.items[ReportKind.folderMoved], [
      const ReportItem('New/One', 'One'),
    ]);
    expect(reporter.logs[0], startsWith('W organizeTitle Gone -> New/Gone\n'));
    expect(reporter.logs[1], startsWith('I organizeTitle One -> New/One\n'));
    expect(result.report.items[ReportKind.fixUndone], [
      const ReportItem('Gone'),
    ]);
    // An undone fix gives no known value.
    expect(result.knownPaths, ['New/One']);
  });

  test('a file changed during the batch is reported by the check', () async {
    final reporter = Reporter(
      onStep: (step) {
        if (step == 'fix 1/1') storage.put('Two/two.rpp', 'changed');
      },
    );

    final result = await run([moves.first], reporter);

    expect(result.report.items[ReportKind.fileLost], [
      const ReportItem('Two/two.rpp', 'changed'),
    ]);
    expect(reporter.logs.last, startsWith('W inventory checked\n'));
  });

  test('creates the missing node files of a repository, undone with the '
      'fix (#181)', () async {
    storage = MemoryStorage()..put('Artist/Album/Song/song.rpp', project);
    final library = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: Layout.classic(),
    );
    Set<String> nodes() => {
      for (final f in storage.files.keys)
        if (p.posix.basename(f) == nodeFileName &&
            !f.startsWith('$migrationFolderName/'))
          f,
    };
    final scanned = await scan(storage, library, writeNodes: false);
    expect(scanned.titles, isEmpty);
    expect(nodes(), isEmpty);
    final fix = proposeFix(scanned.candidates.single, library);
    expect(fix.parentLevels, ['artist', 'album']);
    expect('${const CreateNode('Artist', 'artist')}', 'create node Artist');

    final result = await run([fix], Reporter());

    expect(result.report.hasErrors, isFalse);
    expect(nodes(), {
      'Artist/$nodeFileName',
      'Artist/Album/$nodeFileName',
      'Artist/Album/Song/$nodeFileName',
    });
    expect((await readNodeFile(storage, 'Artist'))!.level, 'artist');
    expect((await readNodeFile(storage, 'Artist/Album'))!.level, 'album');
    final rescanned = await scan(storage, library, writeNodes: false);
    expect(rescanned.titles.single.path, 'Artist/Album/Song');

    final migration = (await Migration.latest(storage))!;
    await undoFix(storage, migration, migration.journal.lastFix!);
    expect(nodes(), isEmpty);
  });

  test('organizes in place a clean title of a repository (#181)', () async {
    storage = MemoryStorage()
      ..put('Artist/Album/Song/Versions/v1/v1.rpp', project)
      ..put('Artist/Album/Song/Versions/v1/Media/a.wav', 'a');
    final library = Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: Layout.classic(),
    );
    final scanned = await scan(storage, library, writeNodes: false);
    expect(scanned.titles, isEmpty);
    final candidate = scanned.candidates.single;
    expect(candidate.title, isNull);
    expect(candidate.issues.isEmpty, isTrue);
    final fix = proposeFix(candidate, library);
    expect(fix, isA<OrganizeTitle>());
    expect(fix.target, fix.path);

    final result = await run([fix], Reporter());

    expect(result.report.hasErrors, isFalse);
    for (final dir in ['Artist', 'Artist/Album', 'Artist/Album/Song']) {
      expect(storage.files.keys, contains('$dir/$nodeFileName'));
    }
    expect(
      storage.files.keys,
      contains('Artist/Album/Song/Versions/v1/Media/a.wav'),
    );
    final rescanned = await scan(storage, library, writeNodes: false);
    expect(rescanned.titles.single.path, 'Artist/Album/Song');
  });

  group('cancelled', () {
    test('during the inventory: nothing moved, resumed next time', () async {
      final reporter = Reporter(cancelAt: 'inventory');

      final result = await run(moves, reporter);

      expect(result.cancelled, isTrue);
      expect(result.report.isEmpty, isTrue);
      expect(result.knownPaths, isEmpty);
      expect(reporter.steps, ['inventory']);
      expect(reporter.logs.last, 'W cancelled after 0 of 2 fixes');
      expect(storage.files.keys, contains('One/one.rpp'));

      // The interrupted inventory is resumed, not started again.
      final next = await runMigrationBatch(
        storage,
        moves,
        usage: const {},
        hash: hash,
        reporter: Reporter(),
        now: DateTime(2026, 11, 13),
      );
      expect(next.cancelled, isFalse);
      expect(migrations(), ['.migration/2026-11-12_000000_000']);
    });

    test('between two fixes: the first one kept', () async {
      final reporter = Reporter(cancelAt: 'fix 1/2');

      final result = await run(moves, reporter);

      expect(result.cancelled, isTrue);
      expect(result.report.items[ReportKind.folderMoved], [
        const ReportItem('New/One', 'One'),
      ]);
      expect(result.knownPaths, ['New/One']);
      expect(storage.files.keys, contains('Two/two.rpp'));
      expect(reporter.steps, ['inventory', 'fix 1/2']);
      expect(reporter.logs.last, 'W cancelled after 1 of 2 fixes');
    });

    test('during the check: every fix kept', () async {
      final reporter = Reporter(cancelAt: 'check');

      final result = await run(moves, reporter);

      expect(result.cancelled, isTrue);
      expect(result.report.items[ReportKind.folderMoved], hasLength(2));
      expect(result.report.items[ReportKind.fileLost], isNull);
      expect(result.knownPaths, ['New/One', 'New/Two']);
      expect(reporter.logs.last, 'W cancelled after 2 of 2 fixes');
    });
  });

  group('inventory alone (SPEC §5.8 step 2)', () {
    Future<bool> take(
      Reporter reporter, {
      Future<String> Function(String)? by,
    }) => takeInventory(
      storage,
      hash: by ?? hash,
      reporter: reporter,
      now: DateTime(2026, 11, 11),
    );

    test('taken alone, then reused by a batch', () async {
      final reporter = Reporter();

      expect(await take(reporter), isTrue);

      expect(reporter.logs, ['I inventory taken']);
      final first = (await Migration.latest(storage))!;
      expect(first.inventory.isComplete, isTrue);
      expect(first.journal.length, 0);
      expect(hashed, hasLength(3));

      // A batch starts a new inventory seeded by it: only the file changed
      // since is hashed again.
      storage.put('Two/two.rpp', 'changed');
      hashed.clear();
      final result = await run([moves.first], Reporter());

      expect(result.report.hasErrors, isFalse);
      expect(migrations(), [
        '.migration/2026-11-11_000000_000',
        '.migration/2026-11-12_000000_000',
      ]);
      expect(hashed, ['Two/two.rpp']);
    });

    test('cancelled, then resumed by a batch', () async {
      final reporter = Reporter();

      final complete = await take(
        reporter,
        by: (path) {
          reporter.cancel();
          return hash(path);
        },
      );

      expect(complete, isFalse);
      expect(reporter.logs, ['W inventory cancelled, to resume']);
      expect(hashed, hasLength(1));
      expect((await Migration.latest(storage))!.inventory.isComplete, isFalse);

      // The batch resumes it, hashing only the files left.
      final done = hashed.single;
      hashed.clear();
      final result = await run(moves, Reporter());

      expect(result.report.hasErrors, isFalse);
      expect(migrations(), ['.migration/2026-11-11_000000_000']);
      expect(hashed, isNot(contains(done)));
      expect(hashed, hasLength(2));
    });

    test('a complete one is followed by a new one, seeded', () async {
      expect(await take(Reporter()), isTrue);
      hashed.clear();

      expect(
        await takeInventory(
          storage,
          hash: hash,
          reporter: Reporter(),
          now: DateTime(2026, 11, 12),
        ),
        isTrue,
      );

      expect(migrations(), hasLength(2));
      expect(hashed, isEmpty);
    });
  });

  group('in an isolate', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('reaharvest_batch_');
      for (final name in ['One', 'Two']) {
        File(p.join(dir.path, name, '${name.toLowerCase()}.rpp'))
          ..createSync(recursive: true)
          ..writeAsStringSync(project);
      }
    });

    tearDown(() => dir.deleteSync(recursive: true));

    test('forwards the steps and log lines, returns the result', () async {
      final reporter = Reporter();

      final result = await runMigrationBatchOn(
        dir.path,
        moves,
        usage: const {},
        hasherOf: sizeHasher,
        reporter: reporter,
      );

      expect(result.cancelled, isFalse);
      expect(result.report.hasErrors, isFalse);
      expect(result.knownPaths, ['New/One', 'New/Two']);
      expect(
        File(p.join(dir.path, 'New', 'Two', 'Versions', 'two', 'two.rpp'))
            .existsSync(),
        isTrue,
      );
      expect(reporter.steps, ['inventory', 'fix 1/2', 'fix 2/2', 'check']);
      expect(reporter.subjects, ['New/One', 'New/Two']);
      // Throttled: the first and the last count of each step get through.
      final events = reporter.events;
      final complete = matches(r'^([1-9]\d*)/\1$');
      for (final step in ['fix 1/2', 'fix 2/2', 'check']) {
        expect(events[events.indexOf(step) - 1], complete);
        expect(events[events.indexOf(step) + 1], startsWith('1/'));
      }
      expect(events.last, complete);
      expect(reporter.logs.last, 'I inventory checked, no file lost');
    });

    test('sends the cancellation to the isolate', () async {
      final reporter = Reporter()..cancel();

      final result = await runMigrationBatchOn(
        dir.path,
        moves,
        usage: const {},
        hasherOf: sizeHasher,
        reporter: reporter,
      );

      expect(result.cancelled, isTrue);
      expect(result.report.items[ReportKind.folderMoved], isNull);
      expect(Directory(p.join(dir.path, 'One')).existsSync(), isTrue);
    });

    test('the cancellation reaches the isolate during a fix', () async {
      final reporter = Reporter(cancelAt: 'fix 1/2');

      final result = await runMigrationBatchOn(
        dir.path,
        moves,
        usage: const {},
        hasherOf: sizeHasher,
        reporter: reporter,
      );

      expect(result.cancelled, isTrue);
      expect(result.knownPaths, ['New/One']);
      expect(Directory(p.join(dir.path, 'Two')).existsSync(), isTrue);
      expect(reporter.steps, ['inventory', 'fix 1/2']);
    });

    test('takes an inventory alone', () async {
      final reporter = Reporter();

      expect(
        await takeInventoryOn(
          dir.path,
          hasherOf: sizeHasher,
          reporter: reporter,
        ),
        isTrue,
      );

      expect(reporter.logs, ['I inventory taken']);
      final migration = await Migration.latest(MountedFolderStorage(dir.path));
      expect(migration!.inventory.files, hasLength(2));
    });

    test('an inventory alone is cancelled, resumable', () async {
      final reporter = Reporter()..cancel();

      expect(
        await takeInventoryOn(
          dir.path,
          hasherOf: sizeHasher,
          reporter: reporter,
        ),
        isFalse,
      );

      final migration = await Migration.latest(MountedFolderStorage(dir.path));
      expect(migration!.inventory.isComplete, isFalse);
    });

    test('rethrows an error of the batch', () async {
      await expectLater(
        runMigrationBatchOn(
          dir.path,
          moves,
          usage: const {},
          hasherOf: failingHasher,
          reporter: Reporter(),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}
