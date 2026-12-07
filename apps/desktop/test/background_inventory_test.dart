import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/background_inventory.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart' show xxh3Hasher;
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_env.dart';

/// Library path of the gate of [gatedHasher]: a file in `.migration/`, left
/// out of the inventory.
const gate = '$migrationFolderName/release';

/// Isolate hasher: waits for the [gate] file, then hashes with XXH3.
Future<String> Function(String) gatedHasher(RepositoryStorage storage) {
  final hash = xxh3Hasher(storage);
  return (path) async {
    while (await storage.stat(gate) == null) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return hash(path);
  };
}

/// The first inventory of an organization, taken in the background (SPEC
/// §5.8 step 2, #264).
void main() {
  setUpLibraryEnv();
  final en = lookupAppLocalizations(const Locale('en'));

  late String repository;
  late MountedFolderStorage storage;

  setUp(() {
    repository = folder('Drive');
    storage = MountedFolderStorage(repository);
    final song = Directory(p.join(repository, 'Artist', 'Album', 'Song'))
      ..createSync(recursive: true);
    File('../../test/fixtures/tracks.rpp')
        .copySync(p.join(song.path, 'v1.rpp'));
  });

  Future<LibraryEntry> organize() {
    final me = container.read(settingsProvider).identity.memberId;
    return catalog.organize(
      displayName: 'Band',
      repository: repository,
      workspace: folder('Work'),
      layout: Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
      members: [Member(me, 'Alice')],
      creator: me,
    );
  }

  /// The inventory tasks, oldest first.
  List<BackgroundTask> inventories() => [
    for (final t in container.read(tasksProvider))
      if (t.label(en) == en.taskInventory('Band')) t,
  ];

  /// Waits until every task has ended.
  Future<void> waitForTasks() async {
    final end = DateTime.now().add(const Duration(seconds: 60));
    while (DateTime.now().isBefore(end)) {
      final tasks = container.read(tasksProvider);
      if (tasks.isNotEmpty && tasks.every((t) => t.isFinished)) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('The tasks did not end');
  }

  /// The migration folders of the repository.
  List<String> migrations() {
    final dir = Directory(p.join(repository, migrationFolderName));
    if (!dir.existsSync()) return [];
    return [
      for (final d in dir.listSync())
        if (d is Directory) p.basename(d.path),
    ]..sort();
  }

  /// Hashes nothing until the [gate] is opened.
  void closeGate() =>
      container.read(backgroundInventoriesProvider).hasherOf = gatedHasher;

  /// Opens the [gate] once the background inventory is asked to stop: its
  /// cancellation reaches the isolate before its first hash ends.
  void openGateOnStop() {
    final sub = Logger.root.onRecord.listen((r) {
      if (r.message.startsWith('Background inventory stopped')) {
        Future(
          () => File(p.join(repository, gate)).createSync(recursive: true),
        );
      }
    });
    addTearDown(sub.cancel);
  }

  test('started by the organization, then reused by a batch', () async {
    final entry = await organize();
    expect(inventories().single.isRunning, isTrue);
    await waitForTasks();

    expect(inventories().single.state, TaskState.done);
    final first = (await Migration.latest(storage))!;
    expect(first.inventory.isComplete, isTrue);
    expect(first.inventory.files.keys, contains('Artist/Album/Song/v1.rpp'));
    expect(first.journal.length, 0);

    final report = await migration.fix(entry.id, [
      OrganizeTitle('Artist/Album/Song', 'Artist/Album/Song', const [
        FixVersion('Artist/Album/Song/v1.rpp', folder: 'v1', label: 'v1'),
      ], level: 'title'),
    ], source: RootKind.repository);

    expect(report!.hasErrors, isFalse);
    // A new inventory, seeded by the first one.
    expect(migrations(), hasLength(2));
  });

  test('a batch asked while it runs stops it, then resumes it', () async {
    closeGate();
    openGateOnStop();
    final entry = await organize();

    final report = await migration.fix(entry.id, [
      OrganizeTitle('Artist/Album/Song', 'Artist/Album/Song', const [
        FixVersion('Artist/Album/Song/v1.rpp', folder: 'v1', label: 'v1'),
      ], level: 'title'),
    ], source: RootKind.repository);

    expect(report!.hasErrors, isFalse);
    expect(inventories().single.state, TaskState.cancelled);
    // The same inventory, completed by the batch.
    expect(migrations(), hasLength(1));
    final latest = (await Migration.latest(storage))!;
    expect(latest.inventory.isComplete, isTrue);
    expect(latest.journal.length, isNonZero);
  });

  test('cancelled, it is resumed at startup', () async {
    closeGate();
    await organize();
    final id = inventories().single.id;
    Future(() => File(p.join(repository, gate)).createSync(recursive: true));
    container.read(tasksProvider.notifier).cancel(id);
    await waitForTasks();
    expect(inventories().single.state, TaskState.cancelled);
    expect((await Migration.latest(storage))!.inventory.isComplete, isFalse);

    await migration.startup();
    expect(inventories(), hasLength(2));
    await waitForTasks();

    expect(inventories().last.state, TaskState.done);
    expect(migrations(), hasLength(1));
    expect((await Migration.latest(storage))!.inventory.isComplete, isTrue);
  });

  test('missing, it is started at startup', () async {
    await organize();
    await waitForTasks();
    Directory(p.join(repository, migrationFolderName))
        .deleteSync(recursive: true);

    await migration.startup();
    await waitForTasks();

    expect(inventories(), hasLength(2));
    expect((await Migration.latest(storage))!.inventory.isComplete, isTrue);
  });

  test('not started at startup when complete, or when the library is '
      'ready', () async {
    final entry = await organize();
    await waitForTasks();

    await migration.startup();
    await waitForTasks();
    expect(inventories(), hasLength(1));

    await catalog.finish(entry.id);
    Directory(p.join(repository, migrationFolderName))
        .deleteSync(recursive: true);
    await migration.startup();
    await waitForTasks();
    expect(inventories(), hasLength(1));
    expect(migrations(), isEmpty);
  });

  test('an unreadable inventory is not started at startup', () async {
    await organize();
    await waitForTasks();
    // A folder where the inventory file is expected.
    final folder = p.join(repository, migrationFolderName, '2099');
    Directory(p.join(folder, Inventory.fileName)).createSync(recursive: true);

    await migration.startup();
    await waitForTasks();

    expect(inventories(), hasLength(1));
  });

  test('removing the library stops it', () async {
    closeGate();
    openGateOnStop();
    final entry = await organize();

    await catalog.remove(entry.id);

    expect(inventories().single.state, TaskState.cancelled);
    expect((await Migration.latest(storage))!.inventory.isComplete, isFalse);
  });

  test('its reporter is cancelled by the task or by its stop', () async {
    final stop = Completer<void>();
    await container.read(tasksProvider.notifier).run(
      (l10n) => l10n.taskStepInventory,
      (task) async {
        final reporter = MigrationTaskReporter(task, 'Band', stop: stop);
        expect(reporter.isCancelled, isFalse);
        stop.complete();
        expect(reporter.isCancelled, isTrue);
        await reporter.whenCancelled;
      },
      quiet: true,
    );
  });
}
