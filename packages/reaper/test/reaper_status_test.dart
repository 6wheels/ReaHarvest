import 'dart:async';
import 'dart:io';

import 'package:reaharvest_reaper/reaharvest_reaper.dart';
import 'package:test/test.dart';

const reaperRow = '"reaper.exe","1234","Console","1","500,000 K"';
const appRow = '"reaharvest.exe","5678","Console","1","90,000 K"';
const noTask = 'INFO: No tasks are running which match the specified criteria.';

/// The answer on [os] when the command exits with [exitCode] and [stdout].
Future<ReaperStatus> detect(String os, int exitCode, [String stdout = '']) =>
    detectReaperStatus(
      os: os,
      run: (cmd, args) async => ProcessResult(0, exitCode, stdout, ''),
    );

void main() {
  group('tasklist', () {
    test('asks for the processes named rea*, as CSV', () async {
      final calls = <(String, List<String>)>[];
      await detectReaperStatus(
        os: 'windows',
        run: (cmd, args) async {
          calls.add((cmd, args));
          return ProcessResult(0, 0, appRow, '');
        },
      );
      expect(calls.single.$1, 'tasklist');
      expect(calls.single.$2, [
        '/FI',
        'IMAGENAME eq rea*',
        '/FO',
        'CSV',
        '/NH',
      ]);
    });

    test('exit code other than 0, with or without output: unknown', () async {
      expect(await detect('windows', 1), ReaperStatus.unknown);
      expect(
        await detect('windows', 1, '$appRow\r\n$reaperRow'),
        ReaperStatus.unknown,
      );
    });

    test('empty output or a message without a CSV row: unknown', () async {
      expect(await detect('windows', 0), ReaperStatus.unknown);
      expect(await detect('windows', 0, noTask), ReaperStatus.unknown);
    });

    test('reaharvest.exe row only: not running', () async {
      expect(
        await detect('windows', 0, '$appRow\r\n'),
        ReaperStatus.notRunning,
      );
    });

    test('reaharvest.exe and reaper.exe rows: running', () async {
      expect(
        await detect('windows', 0, '$appRow\r\n$reaperRow\r\n'),
        ReaperStatus.running,
      );
    });

    test('a reaper.exe row in any case: running', () async {
      expect(
        await detect('windows', 0, reaperRow.toUpperCase()),
        ReaperStatus.running,
      );
    });

    // The filter then matches no process: `tasklist` only prints a message.
    test('ReaHarvest renamed by the user, REAPER closed: unknown', () async {
      expect(await detect('windows', 0, '$noTask\r\n'), ReaperStatus.unknown);
    });
  });

  for (final os in ['macos', 'linux']) {
    group('pgrep on $os', () {
      test('asks for the process named reaper, ignoring case', () async {
        final calls = <(String, List<String>)>[];
        await detectReaperStatus(
          os: os,
          run: (cmd, args) async {
            calls.add((cmd, args));
            return ProcessResult(0, 1, '', '');
          },
        );
        expect(calls.single.$1, 'pgrep');
        expect(calls.single.$2, ['-ix', 'reaper']);
      });

      test('exit code 0: running', () async {
        expect(await detect(os, 0, '4321'), ReaperStatus.running);
      });

      test('exit code 1: not running', () async {
        expect(await detect(os, 1), ReaperStatus.notRunning);
      });

      test('exit code 2 or 3: unknown', () async {
        expect(await detect(os, 2), ReaperStatus.unknown);
        expect(await detect(os, 3), ReaperStatus.unknown);
      });
    });
  }

  group('command', () {
    test('missing: unknown', () async {
      for (final os in ['windows', 'linux']) {
        final status = await detectReaperStatus(
          os: os,
          run: (cmd, args) async => throw ProcessException(cmd, args),
        );
        expect(status, ReaperStatus.unknown);
      }
    });

    test('hanging: unknown after the timeout', () async {
      final status = await detectReaperStatus(
        os: 'linux',
        run: (cmd, args) => Completer<ProcessResult>().future,
        timeout: const Duration(milliseconds: 10),
      );
      expect(status, ReaperStatus.unknown);
    });

    test('defaults to the one of the current OS', () async {
      final commands = <String>[];
      await detectReaperStatus(
        run: (cmd, args) async {
          commands.add(cmd);
          return ProcessResult(0, 1, '', '');
        },
      );
      expect(commands, [Platform.isWindows ? 'tasklist' : 'pgrep']);
    });
  });
}
