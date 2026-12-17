// coverage:ignore-file
// Frame timing helpers shared by the profile-mode benchmarks of
// integration_test/perf (perf_test.dart, navigation_perf_test.dart).

import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Time of a frame: its slowest side, build or raster, in milliseconds.
double frameMs(FrameTiming t) =>
    (t.buildDuration > t.rasterDuration ? t.buildDuration : t.rasterDuration)
        .inMicroseconds /
    1000;

double percentile(List<double> values, double fraction) {
  final sorted = [...values]..sort();
  return sorted[(fraction * sorted.length).ceil().clamp(1, sorted.length) - 1];
}

/// Scrolls [position] from top to bottom, one step per frame.
Future<void> scrollThrough(
  WidgetTester tester,
  ScrollPosition position, {
  int steps = 200,
}) async {
  for (var i = 1; i <= steps; i++) {
    position.jumpTo(position.maxScrollExtent * i / steps);
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Frame timings of the engine, collected from its creation until
/// [dispose].
class FrameRecorder {
  FrameRecorder(this.binding, this.tester) {
    binding.addTimingsCallback(_onTimings);
  }

  final IntegrationTestWidgetsFlutterBinding binding;
  final WidgetTester tester;

  /// Every frame timing received, until cleared.
  final timed = <FrameTiming>[];

  var _frames = <double>[];

  void _onTimings(List<FrameTiming> timings) {
    timed.addAll(timings);
    _frames.addAll(timings.map(frameMs));
  }

  void dispose() => binding.removeTimingsCallback(_onTimings);

  /// Times of the frames built while [action] runs. The timings reach the
  /// callback some time after their frames, hence the wait.
  Future<List<double>> collect(Future<void> Function() action) async {
    _frames = [];
    await action();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 2)),
    );
    await tester.pump();
    return _frames;
  }
}
