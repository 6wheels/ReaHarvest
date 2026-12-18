import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/single_instance.dart';

/// The Dart executable of the SDK running the tests (flutter_tester cannot run
/// a script).
final _dart = () {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) {
    throw StateError('FLUTTER_ROOT is not set: run the tests with flutter');
  }
  return p.join(
    root,
    'bin',
    'cache',
    'dart-sdk',
    'bin',
    Platform.isWindows ? 'dart.exe' : 'dart',
  );
}();

void main() {
  late Directory folder;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('reaharvest_instance');
    addTearDown(() => folder.deleteSync(recursive: true));
  });

  group('lock', () {
    test('is taken, refused while held, then freed', () {
      final first = InstanceLock.tryAcquire(folder.path);
      expect(first, isNotNull);
      // Locks of one process do not exclude each other outside Windows.
      if (Platform.isWindows) {
        expect(InstanceLock.tryAcquire(folder.path), isNull);
      }
      first!.release();
      final again = InstanceLock.tryAcquire(folder.path);
      expect(again, isNotNull);
      again!.release();
    });

    test('recognizes a lock conflict among the operating system errors', () {
      expect(InstanceLock.isLockConflict(33, os: 'windows'), isTrue);
      expect(InstanceLock.isLockConflict(32, os: 'windows'), isTrue);
      expect(InstanceLock.isLockConflict(5, os: 'windows'), isFalse);
      expect(InstanceLock.isLockConflict(35, os: 'macos'), isTrue);
      expect(InstanceLock.isLockConflict(13, os: 'macos'), isTrue);
      expect(InstanceLock.isLockConflict(11, os: 'macos'), isFalse);
      expect(InstanceLock.isLockConflict(11, os: 'linux'), isTrue);
      expect(InstanceLock.isLockConflict(13, os: 'linux'), isTrue);
      expect(InstanceLock.isLockConflict(5, os: 'linux'), isFalse);
      expect(InstanceLock.isLockConflict(null, os: 'linux'), isFalse);
    });

    test('throws when the lock fails for another reason', () {
      // The data folder is a file: no lock file can be created in it.
      final file = File(p.join(folder.path, 'file'))..writeAsStringSync('');
      expect(
        () => InstanceLock.tryAcquire(file.path),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('creates the data folder', () {
      final data = p.join(folder.path, 'a', 'b');
      InstanceLock.tryAcquire(data)!.release();
      expect(Directory(data).existsSync(), isTrue);
    });

    test('is refused by a live process, taken over after its crash', () async {
      final child = await Process.start(_dart, [
        p.join('test', 'single_instance_holder.dart'),
        folder.path,
      ]);
      addTearDown(() async {
        child.kill();
        await child.exitCode;
      });
      final lines = child.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      expect(await lines.first, 'locked');
      expect(InstanceLock.tryAcquire(folder.path), isNull);

      child.kill();
      await child.exitCode;
      final taken = InstanceLock.tryAcquire(folder.path);
      expect(taken, isNotNull);
      taken!.release();
    });
  });

  group('activation', () {
    late int shown;
    late Completer<void> next;

    void onShow() {
      shown++;
      next.complete();
      next = Completer<void>();
    }

    setUp(() {
      shown = 0;
      next = Completer<void>();
    });

    test('the second instance asks, the first one shows its window', () async {
      final server = await ActivationServer.start(folder.path, onShow);
      addTearDown(server.close);

      expect(await requestActivation(folder.path), isTrue);
      await next.future.timeout(const Duration(seconds: 5));
      expect(shown, 1);
    });

    test('ignores any other request and broken connections', () async {
      final server = await ActivationServer.start(folder.path, onShow);
      addTearDown(server.close);
      final port = int.parse(
        File(p.join(folder.path, 'instance.port')).readAsStringSync(),
      );

      final other = await Socket.connect(InternetAddress.loopbackIPv4, port);
      other.write('hello');
      await other.close();
      other.destroy();
      (await Socket.connect(InternetAddress.loopbackIPv4, port)).destroy();
      // A later valid request is still served.
      expect(await requestActivation(folder.path), isTrue);
      await next.future.timeout(const Duration(seconds: 5));
      expect(shown, 1);
    });

    test('is not reached once closed', () async {
      final server = await ActivationServer.start(folder.path, onShow);
      await server.close();
      expect(File(p.join(folder.path, 'instance.port')).existsSync(), isFalse);
      expect(await requestActivation(folder.path), isFalse);
      // Closing again, port file already gone.
      await server.close();
    });

    test('is not reached through a stale port file', () async {
      // A port that nothing listens on: bound, then released.
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = socket.port;
      await socket.close();
      final file = File(p.join(folder.path, 'instance.port'));
      file.writeAsStringSync('$port');
      expect(await requestActivation(folder.path), isFalse);
      file.writeAsStringSync('not a port');
      expect(await requestActivation(folder.path), isFalse);
    });
  });
}
