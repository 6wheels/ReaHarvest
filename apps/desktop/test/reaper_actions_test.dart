import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import 'library_env.dart';

void main() {
  setUpLibraryEnv();

  test('opens versions and backups in REAPER', () async {
    final song = await bandWithSong();
    await versions.adopt(title(), version('v1.rpp'), 'main');
    final id = version('v1.rpp').metadata!.id;
    await versions.backup(title(), version('v1.rpp'));
    final saved = (await container.read(
      historyProvider((title().id, version('v1.rpp').fileName)).future,
    )).single;
    expect(saved.versionId, id);
    final project = File(p.join(song, 'Versions', 'v1', 'v1.rpp'));

    // REAPER not found.
    expect(await reaper.openVersion(title(), version('v1.rpp')), isFalse);
    expect(await reaper.openBackup(title(), saved), isFalse);
    expect(launched, isEmpty);

    await container
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(reaperExecutable: 'reaper.exe'));
    expect(await reaper.openVersion(title(), version('v1.rpp')), isTrue);
    expect(await reaper.openBackup(title(), saved), isTrue);
    // The window option applies after each opening.
    expect(shell.calls, isEmpty);
    await container
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(onProjectOpen: ProjectOpenAction.minimize));
    await reaper.openVersion(title(), version('v1.rpp'));
    await reaper.openBackup(title(), saved);
    expect(shell.calls, ['minimize', 'minimize']);
    launched.removeRange(2, 4);

    expect(launched, [
      project.path,
      p.joinAll([
        p.dirname(p.dirname(p.dirname(song))),
        ...saved.path.split('/'),
      ]),
    ]);
  });

  test('normalizes the paths of a backup while REAPER runs, without a '
      'question (#328)', () async {
    await bandWithSong();
    await versions.adopt(title(), version('v1.rpp'), 'main');
    await versions.backup(title(), version('v1.rpp'));
    final saved = (await container.read(
      historyProvider((title().id, version('v1.rpp').fileName)).future,
    )).single;
    final band = container.read(settingsProvider).libraries.single.libraryRoot;
    final file = File(p.joinAll([band, ...saved.path.split('/')]));
    // As REAPER lengthens them on a save.
    file.writeAsStringSync(
      file.readAsStringSync().replaceFirst(
        RegExp('RECORD_PATH .*'),
        'RECORD_PATH "../Media/../Media" ""',
      ),
    );
    await container
        .read(settingsProvider.notifier)
        .change((s) => s.copyWith(reaperExecutable: 'reaper.exe'));
    reaperState = ReaperStatus.running;
    reaperChecks = 0;

    expect(await reaper.openBackup(title(), saved), isTrue);

    expect(file.readAsStringSync(), contains('RECORD_PATH'));
    expect(file.readAsStringSync(), isNot(contains('../Media/../Media')));
    expect(reaperChecks, 0);
  });
}
