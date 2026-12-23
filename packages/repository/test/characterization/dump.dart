// Text of a scan, of a fix and of its plan, written field by field (never
// with the `toString` of a type of `lib/`), and its comparison with the
// expected file.

import 'dart:io';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'trees.dart' show treeIdPrefix;

/// Compares [actual] with `expected/<name>.txt`; with `UPDATE_DUMPS` set,
/// rewrites it and fails.
void expectDump(String name, String actual) {
  final file = File('test/characterization/expected/$name.txt');
  if (Platform.environment.containsKey('UPDATE_DUMPS')) {
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(actual);
    fail('Rewrote ${file.path}: run again without UPDATE_DUMPS');
  }
  expect(file.existsSync(), isTrue, reason: 'No ${file.path}');
  expect(actual, file.readAsStringSync());
}

/// Lines of a dump. A null value or an empty list is left out.
final class Dump {
  final _text = StringBuffer();

  /// Names of the fields that held a value: not null, empty nor zero.
  final fields = <String>{};

  void line(int depth, String text) => _text.writeln('${'  ' * depth}$text');

  void field(int depth, String name, Object? value, {String? of}) {
    if (value == null ||
        (value is Iterable && value.isEmpty) ||
        (value is Map && value.isEmpty)) {
      return;
    }
    if (of != null && value != '' && value != 0) fields.add('$of.$name');
    switch (value) {
      case Map():
        line(depth, '$name:');
        for (final MapEntry(:key, :value) in value.entries) {
          field(depth + 1, '$key', value);
        }
      case Iterable():
        line(depth, '$name:');
        for (final element in value) {
          _value(depth + 1, '-', '$element');
        }
      default:
        _value(depth, '$name:', '$value');
    }
  }

  void _value(int depth, String head, String value) {
    final lines = value.split('\n');
    if (lines.length == 1) {
      line(depth, '$head ${value.isEmpty ? '""' : value}');
      return;
    }
    line(depth, head);
    for (final part in lines) {
      line(depth + 1, part);
    }
  }

  /// The text, each generated id replaced by a placeholder numbered in order
  /// of first appearance.
  @override
  String toString() {
    final ids = <String, String>{};
    return _text.toString().replaceAllMapped(
      RegExp(r'\b[0-7][0-9A-HJKMNP-TV-Z]{25}\b'),
      (m) => m[0]!.startsWith(treeIdPrefix)
          ? m[0]!
          : ids.putIfAbsent(m[0]!, () => '<id${ids.length + 1}>'),
    );
  }
}

/// Text of [result] and of the node files [written] by the scan, by path.
void dumpScan(Dump dump, ScanResult result, List<(String, NodeFile)> written) {
  for (final title in result.titles) {
    _title(dump, title);
  }
  for (final candidate in result.candidates) {
    _candidate(dump, candidate);
  }
  final projects = _projects(result);
  for (final path in projects.keys.toList()..sort()) {
    _project(dump, path, projects[path]!);
  }
  for (final path in projects.keys.toList()..sort()) {
    _references(dump, path, projects[path]!);
  }
  _library(dump, result, written);
}

void _title(Dump dump, Title title) {
  const of = 'title';
  dump
    ..line(0, 'title')
    ..field(1, 'path', title.path, of: of)
    ..field(1, 'id', title.id, of: of)
    ..field(1, 'levels', title.levels, of: of)
    ..field(1, 'tags', title.tags, of: of)
    ..field(1, 'versions', [for (final v in title.versions) v.fileName], of: of)
    ..field(1, 'versionStatuses', {
      for (final key in title.versionStatuses.keys.toList()..sort())
        key: title.versionStatuses[key],
    }, of: of)
    ..field(1, 'trashedVersions', title.trashedVersions, of: of)
    ..field(1, 'trashSize', title.trashSize, of: of)
    ..field(1, 'backups', title.backupCount, of: of);
}

void _candidate(Dump dump, ScanCandidate candidate) {
  const of = 'candidate';
  dump
    ..line(0, 'candidate')
    ..field(1, 'root', candidate.root, of: of)
    ..field(1, 'title', candidate.title, of: of)
    ..field(1, 'versions', [
      for (final v in candidate.versions) v.fileName,
    ], of: of);
  _issues(dump, 1, candidate.issues.items);
}

/// The lines of [items], the kinds in [ReportKind] order.
void _issues(
  Dump dump,
  int depth,
  Map<ReportKind, List<ReportItem>> items, {
  String? of = 'issue',
}) {
  for (final kind in ReportKind.values) {
    for (final item in items[kind] ?? const <ReportItem>[]) {
      if (of != null) dump.fields.add('$of.kind');
      dump
        ..line(depth, kind.name)
        ..field(depth + 1, 'path', item.path, of: of)
        ..field(depth + 1, 'detail', item.detail, of: of)
        ..field(depth + 1, 'level', item.level?.key, of: of)
        ..field(depth + 1, 'target', item.target, of: of);
    }
  }
}

/// Every version of the titles and of the candidates, by library path.
Map<String, Version> _projects(ScanResult result) {
  final projects = <String, Version>{
    for (final title in result.titles)
      for (final v in title.versions) joinPath(title.path, v.fileName): v,
  };
  for (final candidate in result.candidates) {
    for (final v in candidate.versions) {
      projects.putIfAbsent(joinPath(candidate.root, v.fileName), () => v);
    }
  }
  return projects;
}

void _project(Dump dump, String path, Version v) {
  const of = 'project';
  dump
    ..line(0, 'project')
    ..field(1, 'path', path, of: of)
    ..field(1, 'folder', v.folder, of: of)
    ..field(1, 'date', v.modified.toIso8601String(), of: of)
    ..field(1, 'sizes', {
      for (final category in SizeCategory.values)
        category.name: ?v.sizes[category],
    }, of: of)
    ..field(1, 'versionId', v.metadata?.id, of: of)
    ..field(1, 'label', v.metadata?.label, of: of)
    ..field(1, 'owner', v.metadata?.owner, of: of)
    ..field(1, 'tempo', v.tempo, of: of)
    ..field(1, 'sampleRate', v.sampleRate, of: of)
    ..field(1, 'length', v.length, of: of)
    ..field(1, 'tracks', v.trackCount, of: of)
    ..field(1, 'items', v.itemCount, of: of)
    ..field(1, 'plugins', [
      for (final p in v.plugins) '${p.kind} | ${p.name} | ${p.identifier}',
    ], of: of)
    ..field(1, 'recordPath', v.recordPath, of: of)
    ..field(1, 'renderFile', v.renderFile, of: of);
}

void _references(Dump dump, String path, Version v) {
  if (v.media.isEmpty && v.namedFiles.isEmpty) return;
  const of = 'references';
  dump
    ..line(0, 'references')
    ..field(1, 'path', path, of: of)
    ..field(1, 'media', v.media, of: of)
    ..field(1, 'namedFiles', v.namedFiles, of: of);
}

void _library(Dump dump, ScanResult result, List<(String, NodeFile)> written) {
  const of = 'library';
  dump.line(0, 'library');
  final unheld = _unheld(result);
  if (unheld.isNotEmpty) dump.fields.add('$of.issues');
  _issues(dump, 1, unheld, of: null);
  dump
    ..field(1, 'corrupted', result.corrupted, of: of)
    ..field(1, 'orphanNodes', result.orphanNodes, of: of)
    ..field(1, 'toAdopt', [
      for (final (title, v) in result.toAdopt) joinPath(title.path, v.fileName),
    ], of: of);
  for (final (path, node) in written) {
    dump
      ..line(1, 'nodeFile')
      ..field(2, 'path', path, of: 'nodeFile')
      ..field(2, 'level', node.level, of: 'nodeFile')
      ..field(2, 'id', node.id, of: 'nodeFile');
  }
}

/// The issues no candidate holds.
Map<ReportKind, List<ReportItem>> _unheld(ScanResult result) {
  bool held(ReportKind kind, ReportItem item) => result.candidates.any(
    (c) => c.issues.items[kind]?.contains(item) ?? false,
  );
  final unheld = <ReportKind, List<ReportItem>>{};
  for (final MapEntry(key: kind, value: items) in result.issues.items.entries) {
    final rest = [
      for (final item in items)
        if (!held(kind, item)) item,
    ];
    if (rest.isNotEmpty) unheld[kind] = rest;
  }
  return unheld;
}

/// Text of [fix] and of its [plan].
void dumpPlan(Dump dump, MigrationFix fix, MediaPlan plan) {
  dump
    ..line(0, 'fix ${fix.kind}')
    ..field(1, 'path', fix.path)
    ..field(1, 'target', fix.target);
  for (final v in fix.versions) {
    dump
      ..line(1, 'version ${v.source}')
      ..field(2, 'folder', v.folder)
      ..field(2, 'label', v.label)
      ..field(2, 'owner', v.owner)
      ..field(2, 'status', v.status);
  }
  dump.line(1, 'operations');
  for (final operation in plan.operations) {
    _operation(dump, operation);
  }
  _report(dump, plan.blocked);
}

void _operation(Dump dump, MediaOperation operation) {
  void write(String type, Map<String, Object?> values) {
    dump.line(2, type);
    for (final MapEntry(:key, :value) in values.entries) {
      dump.field(3, key, value);
    }
  }

  switch (operation) {
    case MoveFile(:final from, :final to, :final role, :final version):
      write('MoveFile', _transfer(from, to, role, version));
    case CopyFile(:final from, :final to, :final role, :final version):
      write('CopyFile', _transfer(from, to, role, version));
    case CreateFolder(:final path, :final version):
      write('CreateFolder', {'path': path, 'version': version});
    case RemoveFolder(:final path):
      write('RemoveFolder', {'path': path});
    case CreateTitle(:final dir, :final level):
      write('CreateTitle', {'dir': dir, 'level': level});
    case CreateNode(:final dir, :final level):
      write('CreateNode', {'dir': dir, 'level': level});
    case SetVersionEntries():
      write('SetVersionEntries', _entries(operation));
    case RewriteProject():
      write('RewriteProject', _rewrite(operation));
  }
}

Map<String, Object?> _transfer(
  String from,
  String to,
  FileRole role,
  String? version,
) => {'from': from, 'to': to, 'role': role.name, 'version': version};

Map<String, Object?> _entries(SetVersionEntries op) => {
  'titleDir': op.titleDir,
  'id': op.id,
  'label': op.label,
  'owner': op.owner,
  'status': op.status,
  'version': op.version,
};

Map<String, Object?> _rewrite(RewriteProject op) => {
  'path': op.path,
  'references': [
    for (final MapEntry(:key, :value) in op.references.entries)
      '$key -> $value',
  ],
  'recordPath': op.recordPath,
  'renderFile': op.renderFile,
  'renderPattern': op.renderPattern,
  'versionId': op.versionId,
  'reported': op.reported,
  'version': op.version,
};

/// The ungrouped lines, then each title group and its version groups, the
/// kinds of each in [ReportKind] order.
void _report(Dump dump, Report report) {
  dump.line(1, 'report');
  _issues(dump, 2, report.ungrouped, of: null);
  for (final group in report.groups) {
    dump.line(2, 'title ${group.title}');
    _issues(dump, 3, group.report.ungrouped, of: null);
    for (final v in group.versions) {
      dump
        ..line(3, 'version ${v.source}')
        ..field(4, 'label', v.label)
        ..field(4, 'owner', v.owner)
        ..field(4, 'status', v.status)
        ..field(4, 'folder', v.folder);
      _issues(dump, 4, v.report.ungrouped, of: null);
    }
  }
}
