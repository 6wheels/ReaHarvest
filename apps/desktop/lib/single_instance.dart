import 'dart:async';
import 'dart:convert';
import 'dart:io';

// Only `dart:` imports: the lock tests run this file in a child process.

/// Exclusive lock on a file of the data folder (SPEC §5.1): one running
/// instance per data folder. The operating system frees it when the process
/// ends, so a crashed instance never blocks the next launch.
final class InstanceLock {
  InstanceLock._(this._file);

  final RandomAccessFile _file;

  /// Takes the lock of [dataDir], created when missing; null when another
  /// process holds it. Any other failure (volume without locks, folder not
  /// writable, I/O error) is thrown as a [FileSystemException]: the caller
  /// goes on without a lock.
  static InstanceLock? tryAcquire(String dataDir) {
    Directory(dataDir).createSync(recursive: true);
    final file = File(_path(dataDir, 'instance.lock'))
        .openSync(mode: FileMode.write);
    try {
      file.lockSync(FileLock.exclusive);
    } on FileSystemException catch (e) {
      file.closeSync();
      if (isLockConflict(e.osError?.errorCode)) return null;
      rethrow;
    }
    return InstanceLock._(file);
  }

  /// Whether [code], the operating system error of a refused lock, means that
  /// another process holds it: Windows ERROR_SHARING_VIOLATION (32) and
  /// ERROR_LOCK_VIOLATION (33); POSIX EAGAIN (11 on Linux, 35 on macOS) and
  /// EACCES (13), which `fcntl` returns on a conflict.
  static bool isLockConflict(int? code, {String? os}) =>
      switch (os ?? Platform.operatingSystem) {
        'windows' => code == 32 || code == 33,
        'macos' => code == 35 || code == 13,
        _ => code == 11 || code == 13,
      };

  /// Frees the lock.
  void release() => _file.closeSync();
}

String _path(String dataDir, String name) =>
    '$dataDir${Platform.pathSeparator}$name';

const _showRequest = 'show';

/// Loopback socket of the running instance, its port written in the data
/// folder: a second launch connects to it to ask for the window.
final class ActivationServer {
  ActivationServer._(this._server, this._portFile);

  final ServerSocket _server;
  final File _portFile;

  /// Listens; [onShow] runs for each show request received.
  static Future<ActivationServer> start(
    String dataDir,
    void Function() onShow,
  ) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final portFile = File(_path(dataDir, 'instance.port'))
      ..writeAsStringSync('${server.port}');
    server.listen((socket) async {
      try {
        final request = await utf8.decoder.bind(socket).join();
        if (request.trim() == _showRequest) onShow();
      } on Object {
        // A broken connection asks nothing.
      } finally {
        socket.destroy();
      }
    });
    return ActivationServer._(server, portFile);
  }

  Future<void> close() async {
    await _server.close();
    if (_portFile.existsSync()) _portFile.deleteSync();
  }
}

/// Asks the instance running on [dataDir] to show its window; false when it
/// cannot be reached (starting up, or a port file left by a crash).
Future<bool> requestActivation(String dataDir) async {
  try {
    final port = int.parse(
      File(_path(dataDir, 'instance.port')).readAsStringSync().trim(),
    );
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      port,
      timeout: const Duration(seconds: 2),
    );
    socket.write(_showRequest);
    await socket.flush();
    await socket.close();
    socket.destroy();
    return true;
  } on Object {
    return false;
  }
}
