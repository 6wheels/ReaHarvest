import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/state/infra/foreground.dart';
import 'package:reaharvest/state/migration_actions.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest_index/reaharvest_index.dart' show xxh3Hasher;
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_env.dart';

/// The start of a batch of fixes: its task, then the fix left to undo.
void main() {
  setUpLibraryEnv();

  late LibraryEntry entry;
  late String band;

  setUp(() async {
    band = p.dirname(p.dirname(p.dirname(await bandWithSong())));
    Directory(p.join(band, 'Artist', 'One')).createSync();
    File('../../test/fixtures/tracks.rpp')
        .copySync(p.join(band, 'Artist', 'One', 'One.rpp'));
    entry = container.read(settingsProvider).libraries.single;
    container.read(tasksProvider.notifier).clearFinished();
    container.listen(foregroundPhaseProvider, (_, _) {});
  });

  Future<Object?> fix() => migration.fix(entry.id, [
    const OrganizeTitle('Artist/One', 'Artist/New/One', [
      FixVersion('Artist/One/One.rpp', folder: 'One', label: 'One'),
    ], level: 'title'),
  ]);

  BackgroundTask task() => container.read(tasksProvider).last;
  // Its media are missing: the title moves as it is.
  final moved = ['Artist', 'New', 'One', 'One.rpp'];

  for (final taken in [false, true]) {
    final turn = 'the turn of the library ${taken ? 'taken' : 'free'}';

    /// Takes the turn of the library, when [taken], until the end returned.
    Completer<void> take() {
      final end = Completer<void>();
      if (taken) {
        unawaited(
          container.read(libraryTurnsProvider).run(entry.id, () => end.future),
        );
      }
      return end;
    }

    test('blocks the interface at once, $turn', () async {
      final end = take();
      final fixing = fix();
      // Before the journal is read, which takes an isolate.
      expect(task().isBlocking, isTrue);
      expect(container.read(foregroundPhaseProvider), ForegroundPhase.waiting);
      end.complete();
      expect(await fixing, isNotNull);
      expect(File(p.joinAll([band, ...moved])).existsSync(), isTrue);
    });

    test('is cancelled while a fix is left to undo, $turn', () async {
      final storage = MountedFolderStorage(band);
      final left = Migration.start(storage);
      await left.inventory.take(xxh3Hasher(storage));
      await left.journal.startFix('organizeTitle', 'Artist/Album/Song');

      final end = take();
      final fixing = fix();
      end.complete();
      expect(await fixing, isNull);
      expect(task().state, TaskState.cancelled);
      expect(
        container.read(interruptedFixesProvider).single.path,
        'Artist/Album/Song',
      );
      // No file touched.
      expect(
        File(p.join(band, 'Artist', 'One', 'One.rpp')).existsSync(),
        isTrue,
      );
      expect(Directory(p.join(band, 'Artist', 'New')).existsSync(), isFalse);
    });
  }
}
