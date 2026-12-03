import 'dart:io';

import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

const fixtures = '../../test/fixtures';

/// The lines of [text] that are not the same in [other], by position.
List<String> changedLines(String text, String other) {
  final a = text.split('\n');
  final b = other.split('\n');
  expect(b.length, a.length);
  return [
    for (var i = 0; i < a.length; i++)
      if (a[i] != b[i]) b[i],
  ];
}

void main() {
  const path = 'Band/Song/v/v.rpp';
  final date = DateTime(2021, 5, 6, 7, 8, 9);

  /// Storage holding the fixture [name], copied, with the date [date].
  MemoryStorage store(String name) {
    final storage = MemoryStorage();
    storage.files[path] = (
      bytes: File('$fixtures/$name').readAsBytesSync(),
      modified: date,
    );
    return storage;
  }

  for (final (name, was) in [
    ('render.rpp', r'RENDER_FILE .\Renders'),
    ('render-file.rpp', r'RENDER_FILE "Renders\Mix final.mp3"'),
    ('media-paths.rpp', r'RENDER_FILE D:\Export\Renders'),
    ('empty.rpp', 'RENDER_FILE ""'),
  ]) {
    test(
      '$name: only the RENDER_FILE line changes, the date is kept',
      () async {
        final storage = store(name);
        final before = String.fromCharCodes(storage.files[path]!.bytes);
        expect(before, contains(was));

        await setRenderTarget(storage, path);

        final after = String.fromCharCodes(storage.files[path]!.bytes);
        final eol = before.contains(String.fromCharCodes([13, 10]))
            ? String.fromCharCode(13)
            : '';
        expect(changedLines(before, after), ['  RENDER_FILE Renders$eol']);
        expect(storage.files[path]!.modified, date);
      },
    );
  }

  test('nothing is written when the target is already Renders', () async {
    final storage = store('empty.rpp');
    await setRenderTarget(storage, path);
    storage.log.clear();

    await setRenderTarget(storage, path);

    expect(storage.log, isEmpty);
    expect(storage.files[path]!.modified, date);
  });

  test('the encoding of the project is kept', () async {
    final storage = store('windows-1252.rpp');
    final before = List<int>.of(storage.files[path]!.bytes);

    await setRenderTarget(storage, path);

    final after = storage.files[path]!.bytes;
    // The non-ASCII bytes stay the single bytes they were.
    expect(
      [...after.where((b) => b > 0x7f)],
      [...before.where((b) => b > 0x7f)],
    );
  });
}
