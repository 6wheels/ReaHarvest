import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/state/infra/reaper_gate.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_env.dart';

/// Which actions of the services wait for REAPER to be closed (SPEC §5.7,
/// #328).
void main() {
  setUpLibraryEnv();

  late String song;
  late Backup backup;

  /// Title `Song`: `v1` adopted with a backup point, `v2` not adopted, `v3`
  /// a copy of `v1`; a file in `Unsorted/`, another in the trash.
  setUp(() async {
    song = await bandWithSong();
    await versions.adopt(title(), version('v1.rpp'), 'main');
    await versions.backup(title(), version('v1.rpp'));
    void copy(String from, String to) =>
        File(p.join(song, 'Versions', to, '$to.rpp'))
          ..createSync(recursive: true)
          ..writeAsStringSync(File(from).readAsStringSync());
    copy('../../test/fixtures/tracks.rpp', 'v2');
    copy(p.join(song, 'Versions', 'v1', 'v1.rpp'), 'v3');
    for (final name in ['Unsorted/a.txt', 'Unsorted/b.txt', '.trash/c.txt']) {
      File(p.join(song, name)).createSync(recursive: true);
    }
    await scans.scanAll();
    backup = (await container.read(
      historyProvider((title().id, version('v1.rpp').fileName)).future,
    )).single;
    reaperChecks = 0;
  });

  final projectActions = <String, Future<Object?> Function()>{
    'adopt': () => versions.adopt(title(), version('v2.rpp'), 'two'),
    'separate a duplicate': () =>
        versions.separateDuplicate(title(), version('v3.rpp')),
    'render target': () =>
        versions.renderIntoRenders(title(), version('v1.rpp')),
    'restore': () => versions.restore(title(), version('v1.rpp'), backup),
    'rename': () => versions.editVersion(
      title(),
      version('v1.rpp'),
      name: 'final',
      label: 'main',
    ),
    'trash': () => versions.trashVersion(title(), version('v1.rpp')),
    'keep only': () => versions.keepOnly(title(), [version('v1.rpp')]),
    'move the title': () => versions.moveTo(title(), 'Artist/Other/Song'),
    'media of a version': () =>
        migration.organizeVersionMedia(title(), version('v1.rpp')),
  };

  for (final MapEntry(key: name, value: action) in projectActions.entries) {
    test('$name: nothing is written while REAPER runs', () async {
      final before = snapshot(root.path);
      reaperState = ReaperStatus.running;
      // A version action throws its cancel, a batch returns no report.
      final cancelled = action().then<Object?>(
        (report) => report,
        onError: (Object error) => error,
      );
      final id = await reaperAsked();
      expect(snapshot(root.path), before);
      gate.cancel(id);
      expect(await cancelled, anyOf(isNull, isA<TaskCancelled>()));
      expect(container.read(tasksProvider).last.state, TaskState.cancelled);
      expect(snapshot(root.path), before);

      // The same action, asked again with REAPER closed.
      reaperState = ReaperStatus.notRunning;
      await action();
      // With warnings: a media of the fixture is missing.
      expect(
        container.read(tasksProvider).last.state,
        anyOf(TaskState.done, TaskState.warning),
      );
      expect(snapshot(root.path), isNot(before));
    });
  }

  final otherActions = <String, Future<Object?> Function()>{
    'label': () => versions.editVersion(
      title(),
      version('v1.rpp'),
      name: 'v1',
      label: 'lead',
    ),
    'status': () => versions.setStatusOf(title(), version('v1.rpp'), 'mixing'),
    'new tag': () => versions.addTag(title(), 'live'),
    'removed tag': () => versions.removeTag(title(), 'live'),
    'backup point': () => versions.backup(title(), version('v1.rpp')),
    'new version': () => versions.addVersion(title(), 'v4', 'four'),
    'duplicate': () =>
        versions.addVersion(title(), 'v5', 'five', source: version('v1.rpp')),
    'purge': () => versions.purge(title(), ['Artist/Album/Song/.trash/c.txt']),
    'unsorted file trashed': () =>
        versions.trashUnsortedFile(title(), 'Artist/Album/Song/Unsorted/a.txt'),
    'unsorted file deleted': () => versions.deleteUnsortedFile(
      title(),
      'Artist/Album/Song/Unsorted/b.txt',
    ),
  };

  for (final MapEntry(key: name, value: action) in otherActions.entries) {
    test('$name: done while REAPER runs, without a check', () async {
      reaperState = ReaperStatus.running;
      await action().timeout(const Duration(seconds: 20));
      expect(container.read(tasksProvider).last.state, TaskState.done);
      expect(reaperChecks, 0);
    });
  }

  test('REAPER started while the change waits for its turn', () async {
    final before = snapshot(song);
    final library = container.read(settingsProvider).libraries.single.id;
    final scan = Completer<void>();
    unawaited(
      container.read(libraryTurnsProvider).run(library, () => scan.future),
    );
    final change = versions.trashVersion(title(), version('v1.rpp'));
    final cancelled = expectLater(change, throwsA(isA<TaskCancelled>()));
    await pumpEventQueue();
    expect(container.read(reaperGateProvider), isEmpty);
    expect(reaperChecks, 0);

    reaperState = ReaperStatus.running;
    scan.complete();
    gate.cancel(await reaperAsked());
    await cancelled;
    expect(snapshot(song), before);
  });
}
