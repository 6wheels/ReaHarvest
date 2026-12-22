// Architecture check (docs/architecture/guardrails.md).
//
// Usage (repository root):
//   dart run reaharvest_lints:check_architecture
//     fails on any violation that the quarantine does not allow.
//   dart run reaharvest_lints:check_architecture --write-quarantine
//     rewrites the quarantine from the current violations, keeping the
//     issue of the entries already there.

import 'dart:io';

import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/quarantine.dart';
import 'package:reaharvest_lints/src/architecture/source_file.dart';

const _quarantinePath = 'tool/architecture_quarantine.json';

/// Folders holding the checked files, by parent: each package and the app.
const _folders = ['lib', 'test', 'integration_test'];

Future<void> main(List<String> args) async {
  final write = args.contains('--write-quarantine');
  if (args.any((arg) => arg != '--write-quarantine')) {
    _fail('Unknown arguments: ${args.join(' ')}');
  }
  if (!File('pubspec.yaml').existsSync() ||
      !Directory('packages').existsSync()) {
    _fail('Run from the repository root.');
  }
  final violations = checkFiles([
    for (final path in _checkedPaths())
      parseSource(path, File(path).readAsStringSync()),
  ]);
  final quarantine = File(_quarantinePath);
  final entries = quarantine.existsSync()
      ? parseQuarantine(quarantine.readAsStringSync())
      : <QuarantineEntry>[];
  if (write) {
    final rewritten = rewriteQuarantine(violations, entries);
    quarantine.writeAsStringSync(encodeQuarantine(rewritten));
    stdout.writeln('$_quarantinePath: ${rewritten.length} entries.');
    return;
  }
  final failures = compareWithQuarantine(
    violations,
    entries,
    await _openIssues(),
  );
  if (failures.isNotEmpty) {
    failures.forEach(stderr.writeln);
    _fail('Architecture check failed: ${failures.length} failures.');
  }
  stdout.writeln(
    'Architecture check OK (${entries.length} quarantined entries).',
  );
}

/// The checked files, relative to the root, `/`-separated.
List<String> _checkedPaths() {
  final parents = [
    ...Directory('packages').listSync().whereType<Directory>(),
    Directory('apps/desktop'),
  ];
  final paths = <String>[
    for (final parent in parents)
      for (final folder in _folders)
        if (Directory('${parent.path}/$folder') case final dir
            when dir.existsSync())
          for (final file in dir.listSync(recursive: true).whereType<File>())
            file.path.replaceAll(r'\', '/'),
  ];
  return paths.where(isCheckedPath).toList()..sort();
}

/// The numbers of the open issues of the repository, read with `gh`.
Future<Set<int>> _openIssues() async {
  final ProcessResult result;
  try {
    result = await Process.run('gh', [
      'issue',
      'list',
      '--state',
      'open',
      '--limit',
      '10000',
      '--json',
      'number',
      '--jq',
      '.[].number',
    ]);
  } on ProcessException catch (error) {
    _fail('GitHub unreachable: gh could not run (${error.message}).');
  }
  if (result.exitCode != 0) {
    _fail(
      'GitHub unreachable or not authenticated (gh exit code '
      '${result.exitCode}): ${result.stderr}',
    );
  }
  return {
    for (final line in (result.stdout as String).split('\n'))
      if (line.trim().isNotEmpty) int.parse(line.trim()),
  };
}

Never _fail(String message) {
  stderr.writeln(message);
  exit(1);
}
