import 'dart:async';
import 'dart:io';

import 'run_command.dart';

/// Whether a REAPER process is running on this machine; [unknown] when the
/// check could not tell.
enum ReaperStatus { running, notRunning, unknown }

/// Looks for a REAPER process (SPEC §5.7). A command missing or not answering
/// within [timeout] is [ReaperStatus.unknown]; it is not killed.
Future<ReaperStatus> detectReaperStatus({
  String? os,
  RunCommand run = runProcess,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final windows = (os ?? Platform.operatingSystem) == 'windows';
  final (executable, arguments, read) = windows
      ? (
          'tasklist',
          ['/FI', 'IMAGENAME eq rea*', '/FO', 'CSV', '/NH'],
          _readTasklist,
        )
      : ('pgrep', ['-ix', 'reaper'], _readPgrep);
  try {
    final result = await run(executable, arguments).timeout(timeout);
    return read(result.exitCode, result.stdout as String);
  } on ProcessException {
    return ReaperStatus.unknown;
  } on TimeoutException {
    return ReaperStatus.unknown;
  }
}

/// The filter also matches ReaHarvest itself: a list without any CSV row is
/// not an answer. The messages of `tasklist` are localized, so never read.
ReaperStatus _readTasklist(int exitCode, String stdout) {
  if (exitCode != 0) return ReaperStatus.unknown;
  final rows = [
    for (final line in stdout.toLowerCase().split('\n'))
      if (line.startsWith('"')) line,
  ];
  if (rows.isEmpty) return ReaperStatus.unknown;
  return rows.any((row) => row.startsWith('"reaper.exe"'))
      ? ReaperStatus.running
      : ReaperStatus.notRunning;
}

/// `pgrep` exits with 0 when a process matches and 1 when none does.
ReaperStatus _readPgrep(int exitCode, String _) => switch (exitCode) {
  0 => ReaperStatus.running,
  1 => ReaperStatus.notRunning,
  _ => ReaperStatus.unknown,
};
