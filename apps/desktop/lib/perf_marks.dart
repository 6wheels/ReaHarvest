// coverage:ignore-file
// Only built with `--dart-define=REAHARVEST_PERF=true` and exercised by the
// release-build benchmark (tool/perf/bench.dart, B1 and B7), which needs the
// real process, window and exit: no test can run it.

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/window_manager.dart';

import 'state/tasks.dart';
import 'state/window_behavior.dart';

/// Build option of the benchmark build (docs/performance.md, B1 and B7).
const perfMode = bool.fromEnvironment('REAHARVEST_PERF');

/// Name of the marks file, in the data folder.
const perfMarksFile = 'perf-marks.txt';

/// Writes the timestamped marks of the benchmark, one line per mark:
/// `<name> <microseconds since the epoch>`.
/// - `main`: [main], when `main()` started;
/// - `first-frame`: the first frame, with the titles served from the index,
///   is built;
/// - `window-event`: [shown] completes, when the event of the window shown
///   reaches Dart;
/// - `window-visible`: the [window] is first seen visible, polled from the
///   first frame on (B1);
/// - `quit`: one second after the first frame and once no task runs (the
///   scan of startup, B7 is measured with no task running), just before the
///   quit request, made through [WindowBehavior.quit] like "Quit" in the
///   tray and the close button.
void startPerfMarks(
  ProviderContainer container,
  String dataFolder, {
  required DateTime main,
  required Window? window,
  required Future<void> shown,
}) {
  final file = File(p.join(dataFolder, perfMarksFile));
  void mark(String name, [DateTime? at]) => file.writeAsStringSync(
    '$name ${(at ?? DateTime.now()).microsecondsSinceEpoch}\n',
    mode: FileMode.append,
    flush: true,
  );
  file.writeAsStringSync('');
  mark('main', main);
  unawaited(shown.then((_) => mark('window-event')));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    mark('first-frame');
    // Polled as often as the event loop allows: the runner shows the window
    // once the first frame is drawn, outside Dart. With no window, or none
    // seen within 5 s, no mark: the benchmark fails.
    final polling = Stopwatch()..start();
    void poll() {
      if (window!.isVisible) return mark('window-visible');
      if (polling.elapsed < const Duration(seconds: 5)) Timer.run(poll);
    }

    if (window != null) poll();
    Timer(const Duration(seconds: 1), () {
      bool busy() =>
          container.read(tasksProvider).any((t) => t.isRunning || t.isQueued);
      Timer.periodic(const Duration(milliseconds: 100), (timer) {
        if (busy()) return;
        timer.cancel();
        mark('quit');
        container.read(windowBehaviorProvider).quit();
      });
    });
  });
}
