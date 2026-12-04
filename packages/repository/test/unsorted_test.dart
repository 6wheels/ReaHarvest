import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

void main() {
  late MemoryStorage storage;

  setUp(() {
    storage = MemoryStorage()
      ..put('A/Song/Song/Song.rpp', 'project')
      ..put('A/Song/Unsorted/b.txt', 'b')
      ..put('A/Song/Unsorted/a.txt', 'aa')
      ..put('A/Song/Unsorted/sub/c.txt', 'c');
  });

  group('readUnsorted', () {
    test('lists the files of the folder, sorted, without subfolders', () async {
      final files = await readUnsorted(storage, 'A/Song');
      expect(
        [for (final f in files) f.path],
        ['A/Song/Unsorted/a.txt', 'A/Song/Unsorted/b.txt'],
      );
      expect(files.first.size, 2);
    });

    test('finds the folder whatever its case', () async {
      final other = MemoryStorage()..put('T/unsorted/x.txt', 'x');
      expect(await readUnsorted(other, 'T'), hasLength(1));
    });

    test('is empty without the folder', () async {
      final other = MemoryStorage()..put('T/T/T.rpp', 'p');
      expect(await readUnsorted(other, 'T'), isEmpty);
    });
  });

  group('trashUnsorted', () {
    test('moves the file to the trash of the title', () async {
      final to = await trashUnsorted(
        storage,
        'A/Song',
        'A/Song/Unsorted/a.txt',
      );
      expect(to, 'A/Song/.trash/a.txt');
      expect(storage.files, contains('A/Song/.trash/a.txt'));
      expect(storage.files, isNot(contains('A/Song/Unsorted/a.txt')));
    });

    test('suffixes the name on a clash', () async {
      storage.put('A/Song/.trash/a.txt', 'old');
      final to = await trashUnsorted(
        storage,
        'A/Song',
        'A/Song/Unsorted/a.txt',
      );
      expect(to, 'A/Song/.trash/a (2).txt');
      expect(storage.text('A/Song/.trash/a.txt'), 'old');
    });

    test('refuses a path that is not an unsorted file', () async {
      for (final path in [
        'A/Song/Song/Song.rpp',
        'A/Song/Unsorted/sub/c.txt',
        'A/Song/Unsorted/missing.txt',
      ]) {
        await expectLater(
          trashUnsorted(storage, 'A/Song', path),
          throwsArgumentError,
        );
      }
      expect(storage.log, isEmpty);
    });
  });

  group('deleteUnsorted', () {
    test('deletes only the file', () async {
      await deleteUnsorted(storage, 'A/Song', 'A/Song/Unsorted/a.txt');
      expect(storage.log, ['delete A/Song/Unsorted/a.txt']);
      expect(storage.files, contains('A/Song/Unsorted/b.txt'));
    });

    test('refuses a path that is not an unsorted file', () async {
      await expectLater(
        deleteUnsorted(storage, 'A/Song', 'A/Song/Song/Song.rpp'),
        throwsArgumentError,
      );
      expect(storage.log, isEmpty);
    });
  });
}
