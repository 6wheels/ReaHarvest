import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart' show xxh3Hasher;
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_env.dart';

/// A batch of fixes, and the undo of a fix, wait for REAPER; a batch reads
/// the index again (SPEC §5.7, §5.8, #328).
void main() {
  setUpLibraryEnv();

  late String band;
  late LibraryId library;

  /// Writes the project [path] of the library, using the media [media].
  void project(String path, String media) =>
      File(p.join(band, p.joinAll(path.split('/'))))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '<REAPER_PROJECT 0.1 "7.0" 0\n  RECORD_PATH "Media" ""\n'
          '  <TRACK\n    <ITEM\n      <SOURCE WAVE\n'
          '        FILE "$media"\n      >\n    >\n  >\n>\n',
        );

  File media(String path) => File(p.join(band, p.joinAll(path.split('/'))));
  Directory inventories() => Directory(p.join(band, migrationFolderName));
  BackgroundTask task() => container.read(tasksProvider).last;

  /// Title `One`, to organize, using a media of `Pool`.
  setUp(() async {
    band = folder('Band');
    project('Artist/Album/One/one.rpp', '../Pool/a.wav');
    project('Artist/Album/Two/two.rpp', 'none.wav');
    media('Artist/Album/Pool/a.wav')
      ..createSync(recursive: true)
      ..writeAsStringSync('a');
    await catalog.addLocal(
      folder: band,
      displayName: '',
      layout: Layout.classic(),
    );
    library = container.read(settingsProvider).libraries.single.id;
  });

  Future<Report?> fix() => migration.fix(library, [
    OrganizeTitle('Artist/Album/One', 'Artist/Album/One', [
      const FixVersion('Artist/Album/One/one.rpp', folder: 'one', label: 'one'),
    ], level: 'title'),
  ]);

  const moved = 'Artist/Album/One/Versions/one/Media/a.wav';

  test('asks before any inventory, then runs once REAPER is closed', () async {
    final before = snapshot(band);
    reaperState = ReaperStatus.running;
    final fixing = fix();
    final id = await reaperAsked();
    expect(inventories().existsSync(), isFalse);
    expect(snapshot(band), before);

    reaperState = ReaperStatus.notRunning;
    await gate.retry(id);
    expect((await fixing)!.hasErrors, isFalse);
    expect(media(moved).existsSync(), isTrue);
    // Used by no other project: moved.
    expect(media('Artist/Album/Pool/a.wav').existsSync(), isFalse);
  });

  test('a media used since the last scan is copied, not moved', () async {
    // Saved in REAPER after the scan.
    project('Artist/Album/Two/two.rpp', '../Pool/a.wav');

    expect((await fix())!.hasErrors, isFalse);

    expect(media(moved).existsSync(), isTrue);
    expect(media('Artist/Album/Pool/a.wav').existsSync(), isTrue);
  });

  test('a failed refresh of the index takes no inventory', () async {
    media(libraryFileName).deleteSync();
    final before = snapshot(band);

    expect(await fix(), isNull);

    expect(task().state, TaskState.failed);
    expect(task().error, contains(band));
    expect(snapshot(band), before);
  });

  test('cancelled during the refresh: no inventory', () async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    container.listen(tasksProvider, (_, tasks) {
      final task = tasks.last;
      if (task.step?.call(l10n) == 'Updating the library' && task.canCancel) {
        container.read(tasksProvider.notifier).cancel(task.id);
      }
    });

    expect(await fix(), isNull);

    expect(task().state, TaskState.cancelled);
    expect(inventories().existsSync(), isFalse);
    expect(media(moved).existsSync(), isFalse);
  });

  test('an undo given up leaves the fix to undo', () async {
    final storage = MountedFolderStorage(band);
    final started = Migration.start(storage);
    await started.inventory.take(xxh3Hasher(storage));
    await started.journal.startFix('organizeTitle', 'Artist/Album/One');
    await started.storage.move(
      'Artist/Album/One/one.rpp',
      'Artist/Album/One/moved.rpp',
    );
    final before = snapshot(band);
    reaperState = ReaperStatus.running;

    final undoing = migration.undoInterruptedFix(library);
    gate.cancel(await reaperAsked());

    expect(await undoing, isNull);
    expect(task().state, TaskState.cancelled);
    expect(snapshot(band), before);
    expect(await unfinishedFixIn(storage), isNotNull);

    reaperState = ReaperStatus.notRunning;
    await migration.undoInterruptedFix(library);
    expect(media('Artist/Album/One/one.rpp').existsSync(), isTrue);
    expect(await unfinishedFixIn(storage), isNull);
  });
}
