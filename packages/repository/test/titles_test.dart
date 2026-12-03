import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

void main() {
  group('moveTitle', () {
    late MemoryStorage storage;

    setUp(() {
      storage = MemoryStorage()
        ..put('Artist/Album/Song/Song/Song.rpp', 'project')
        ..put('Artist/Album/Song/Assets/a.wav', 'audio')
        ..put('Artist/Other/Existing/Existing/Existing.rpp', 'project');
    });

    test('moves the title folder with everything in it', () async {
      await moveTitle(storage, 'Artist/Album/Song', 'Artist/Other/Song');

      expect(storage.files, contains('Artist/Other/Song/Song/Song.rpp'));
      expect(storage.files, contains('Artist/Other/Song/Assets/a.wav'));
      expect(
        storage.files.keys.any((f) => f.startsWith('Artist/Album/Song')),
        isFalse,
      );
      expect(storage.log, ['move Artist/Album/Song Artist/Other/Song']);
    });

    test('creates the missing level folders', () async {
      await moveTitle(storage, 'Artist/Album/Song', 'New/_Unassigned/Song');

      expect(storage.dirs, containsAll(['New', 'New/_Unassigned']));
      expect(storage.files, contains('New/_Unassigned/Song/Song/Song.rpp'));
      expect(storage.log, [
        'createDirectory New',
        'createDirectory New/_Unassigned',
        'move Artist/Album/Song New/_Unassigned/Song',
      ]);
    });

    test('refuses an existing target and writes nothing', () async {
      await expectLater(
        moveTitle(storage, 'Artist/Album/Song', 'Artist/Other/Existing'),
        throwsA(
          isA<TitleTargetExistsException>().having(
            (e) => e.path,
            'path',
            'Artist/Other/Existing',
          ),
        ),
      );

      expect(storage.log, isEmpty);
      expect(storage.files, contains('Artist/Album/Song/Song/Song.rpp'));
      expect(
        const TitleTargetExistsException('a/b').toString(),
        'A folder already exists at a/b',
      );
    });

    test('removes the level folders it created when the move fails', () async {
      // Two folders created, then the move fails.
      storage.failAt = 3;

      await expectLater(
        moveTitle(storage, 'Artist/Album/Song', 'New/Album/Song'),
        throwsA(isA<InjectedFailure>()),
      );

      expect(storage.files, contains('Artist/Album/Song/Song/Song.rpp'));
      expect(storage.dirs, isNot(contains('New')));
      expect(storage.dirs, isNot(contains('New/Album')));
      expect(storage.log, [
        'createDirectory New',
        'createDirectory New/Album',
        'delete New/Album',
        'delete New',
      ]);
    });

    test('keeps the folders that were already there when it fails', () async {
      storage.failAt = 2;

      await expectLater(
        moveTitle(storage, 'Artist/Album/Song', 'Artist/Single/Song'),
        throwsA(isA<InjectedFailure>()),
      );

      expect(storage.dirs, contains('Artist'));
      expect(storage.dirs, isNot(contains('Artist/Single')));
    });

    test('rethrows the first failure when the cleanup fails too', () async {
      // The move fails, then the cleanup too: the first failure comes out.
      storage
        ..failAt = 2
        ..failAfter = true;

      await expectLater(
        moveTitle(storage, 'Artist/Album/Song', 'Artist/Single/Song'),
        throwsA(isA<InjectedFailure>()),
      );

      expect(storage.files, contains('Artist/Album/Song/Song/Song.rpp'));
    });
  });
}
