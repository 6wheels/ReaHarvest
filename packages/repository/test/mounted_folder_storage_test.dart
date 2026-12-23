import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

/// A file that only records its calls in [calls]; those of [failing] throw,
/// after being recorded.
final class _FakeFile implements File {
  _FakeFile(this.path, this.parent, this.calls, this.failing);

  @override
  final String path;
  @override
  final Directory parent;
  final List<String> calls;
  final Set<String> failing;

  Future<T> call<T>(String name, T result) async {
    calls.add(name);
    if (failing.contains(name)) throw FileSystemException(name);
    return result;
  }

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      call('open', _FakeAccess(this));

  @override
  Future<File> rename(String newPath) => call('rename', this);

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      call('delete', this);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeAccess implements RandomAccessFile {
  _FakeAccess(this._file);

  final _FakeFile _file;

  @override
  Future<RandomAccessFile> writeFrom(
    List<int> buffer, [
    int start = 0,
    int? end,
  ]) => _file.call('write', this);

  @override
  Future<RandomAccessFile> flush() => _file.call('flush', this);

  @override
  Future<void> close() => _file.call<void>('close', null);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory root;
  late MountedFolderStorage storage;

  setUp(() {
    root = Directory.systemTemp.createTempSync('reaharvest_storage_');
    storage = MountedFolderStorage(root.path);
  });

  tearDown(() => root.deleteSync(recursive: true));

  group('on a real folder', () {
    List<String> names() =>
        [for (final e in root.listSync(recursive: true)) p.basename(e.path)]
          ..sort();

    test('writes a new file, then replaces its content', () async {
      await storage.write(
        'sub/a.txt',
        Stream.fromIterable([
          utf8.encode('one, '),
          Uint8List(0),
          [50],
        ]),
      );
      final file = File(p.join(root.path, 'sub', 'a.txt'));
      expect(file.readAsStringSync(), 'one, 2');

      // A longer temporary file left by a crash is not mixed in.
      File('${file.path}$tempSuffix').writeAsStringSync('left by a crash');
      await storage.write('sub/a.txt', Stream.value(utf8.encode('new')));
      expect(file.readAsStringSync(), 'new');
      expect(names(), ['a.txt', 'sub']);
    });

    test('a stream failing after a chunk leaves the target', () async {
      final file = File(p.join(root.path, 'a.txt'))..writeAsStringSync('old');
      Stream<List<int>> failing() async* {
        yield [65];
        throw const FormatException('cut');
      }

      await expectLater(
        storage.write('a.txt', failing()),
        throwsA(isA<FormatException>()),
      );
      expect(file.readAsStringSync(), 'old');
      expect(names(), ['a.txt']);
    });

    test('a refused rename leaves the target', () async {
      // A folder at the target.
      File(p.join(root.path, 'a', 'kept.txt'))
        ..createSync(recursive: true)
        ..writeAsStringSync('kept');

      await expectLater(
        storage.write('a', Stream.value([65])),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        File(p.join(root.path, 'a', 'kept.txt')).readAsStringSync(),
        'kept',
      );
      expect(names(), ['a', 'kept.txt']);
    });
  });

  group('the calls of a write', () {
    /// The calls on the temporary file of a write of one chunk where
    /// [failing] fail, and the error thrown.
    Future<(List<String>, String?)> write(Set<String> failing) async {
      final calls = <String>[];
      String? error;
      await IOOverrides.runZoned(() async {
        try {
          await storage.write('a.txt', Stream.value([65]));
        } on FileSystemException catch (e) {
          error = e.message;
        }
      }, createFile: (path) => _FakeFile(path, root, calls, failing));
      return (calls, error);
    }

    test('synced, closed, then renamed', () async {
      final (calls, error) = await write({});
      expect(calls, ['open', 'write', 'flush', 'close', 'rename']);
      expect(error, isNull);
    });

    for (final (step, expected) in [
      ('open', ['open', 'delete']),
      ('write', ['open', 'write', 'close', 'delete']),
      ('flush', ['open', 'write', 'flush', 'close', 'delete']),
      ('close', ['open', 'write', 'flush', 'close', 'delete']),
      ('rename', ['open', 'write', 'flush', 'close', 'rename', 'delete']),
    ]) {
      test('a failed $step: cleaned up, its error thrown', () async {
        final (calls, error) = await write({step});
        expect(calls, expected);
        expect(error, step);
      });

      test('a failed $step: a failed clean-up does not hide it', () async {
        final (calls, error) = await write({
          step,
          'delete',
          if (step != 'rename') 'close',
        });
        expect(calls, expected);
        expect(error, step);
      });
    }
  });
}
