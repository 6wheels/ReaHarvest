import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'conventions.dart';
import 'windows_hidden.dart' as windows;

/// [RepositoryStorage] over a local, mounted or provider-synchronized folder
/// (SPEC §3.0). Symbolic links are not followed. On Windows, the files and
/// folders it creates with a dot-prefixed name get the hidden attribute
/// (SPEC §3.2).
final class MountedFolderStorage implements RepositoryStorage {
  MountedFolderStorage(this.root);

  final String root;

  String _abs(String path) =>
      path.isEmpty ? root : p.joinAll([root, ...path.split('/')]);

  String _rel(String abs) => p.split(p.relative(abs, from: root)).join('/');

  /// Hides the dot-prefixed segments of [path] on Windows.
  void _hideDotSegments(String path) {
    if (!Platform.isWindows) return;
    final segments = path.split('/');
    for (var i = 0; i < segments.length; i++) {
      if (segments[i].startsWith('.')) {
        windows.hide(_abs(segments.sublist(0, i + 1).join('/')));
      }
    }
  }

  StorageEntry _entry(String path, FileStat stat) => StorageEntry(
    path: path,
    isDirectory: stat.type == FileSystemEntityType.directory,
    size: stat.size,
    modified: stat.modified,
  );

  @override
  Future<List<StorageEntry>> list(String dir, {bool recursive = false}) async {
    final entries = <StorageEntry>[];
    final stream = Directory(_abs(dir))
        .list(recursive: recursive, followLinks: false);
    await for (final e in stream) {
      if (e is Link) continue;
      final stat = await e.stat();
      if (stat.type == FileSystemEntityType.notFound) continue;
      entries.add(_entry(_rel(e.path), stat));
    }
    return entries;
  }

  @override
  Future<StorageEntry?> stat(String path) async {
    final stat = await FileStat.stat(_abs(path));
    if (stat.type == FileSystemEntityType.notFound) return null;
    return _entry(path, stat);
  }

  @override
  Stream<List<int>> read(String path) => File(_abs(path)).openRead();

  @override
  Future<void> write(String path, Stream<List<int>> content) async {
    final target = File(_abs(path));
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}$tempSuffix');
    try {
      await _writeSynced(tmp, content);
      await tmp.rename(target.path);
    } on Object {
      // Whatever failed, the target is as it was: the first error is thrown.
      await _quietly(tmp.delete);
      rethrow;
    }
    _hideDotSegments(path);
  }

  /// Writes [content] to [file], on the disk once done: `IOSink.flush` would
  /// only hand the bytes to the system, and a rename could survive a power
  /// cut without them.
  static Future<void> _writeSynced(File file, Stream<List<int>> content) async {
    final out = await file.open(mode: FileMode.writeOnly);
    try {
      await for (final chunk in content) {
        await out.writeFrom(chunk);
      }
      await out.flush();
    } on Object {
      // Closed whatever failed, so that the file can be removed.
      await _quietly(out.close);
      rethrow;
    }
    await out.close();
  }

  /// Runs [cleanUp] after a failure, whose error it never replaces.
  static Future<void> _quietly(Future<void> Function() cleanUp) async {
    try {
      await cleanUp();
    } on Object {
      // The error that led here is the one to throw.
    }
  }

  @override
  Future<void> append(String path, List<int> bytes) async {
    final target = File(_abs(path));
    await target.parent.create(recursive: true);
    final file = await target.open(mode: FileMode.append);
    try {
      await file.writeFrom(bytes);
      await file.flush();
    } finally {
      await file.close();
    }
    _hideDotSegments(path);
  }

  @override
  Future<void> move(String from, String to) async {
    final target = _abs(to);
    if (await FileSystemEntity.type(target) != FileSystemEntityType.notFound) {
      throw FileSystemException('Target already exists', target);
    }
    await Directory(p.dirname(target)).create(recursive: true);
    final source = _abs(from);
    if (await FileSystemEntity.isDirectory(source)) {
      await Directory(source).rename(target);
    } else {
      await File(source).rename(target);
    }
    _hideDotSegments(to);
  }

  @override
  Future<void> createDirectory(String path) async {
    await Directory(_abs(path)).create(recursive: true);
    _hideDotSegments(path);
  }

  @override
  Future<void> delete(String path) async {
    final abs = _abs(path);
    if (await FileSystemEntity.isDirectory(abs)) {
      await Directory(abs).delete(recursive: true);
    } else {
      await File(abs).delete();
    }
  }

  /// Not recursive: the system refuses a folder that is not empty.
  @override
  Future<void> deleteEmptyDirectory(String path) =>
      Directory(_abs(path)).delete();

  @override
  Future<void> setModified(String path, DateTime modified) =>
      File(_abs(path)).setLastModified(modified);
}
