import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:reaharvest/window_shown.dart';

void main() {
  const delay = Duration(milliseconds: 20);

  /// Runs [shownOrLate] on [shown], counting the starts and the warnings.
  Future<(int Function(), List<String>)> start(Future<Object?> shown) async {
    final warnings = <String>[];
    final sub = Logger.root.onRecord.listen((r) {
      if (r.level == Level.WARNING) warnings.add(r.message);
    });
    addTearDown(sub.cancel);
    var starts = 0;
    unawaited(shownOrLate(shown, delay: delay).then((_) => starts++));
    return (() => starts, warnings);
  }

  test('starts once the window is shown, with no warning', () async {
    final shown = Completer<void>();
    final (starts, warnings) = await start(shown.future);
    await Future<void>.delayed(Duration.zero);
    expect(starts(), 0);
    shown.complete();
    await Future<void>.delayed(delay * 2);
    expect(starts(), 1);
    expect(warnings, isEmpty);
  });

  test(
    'starts once with a warning when the window shown never comes',
    () async {
      final shown = Completer<void>();
      final (starts, warnings) = await start(shown.future);
      await Future<void>.delayed(delay * 2);
      expect(starts(), 1);
      expect(warnings, [contains('Window shown not seen')]);
      // Shown late: nothing starts again.
      shown.complete();
      await Future<void>.delayed(delay * 2);
      expect(starts(), 1);
    },
  );

  test('accepts a future of any type: Future.wait completes', () async {
    final a = Completer<void>();
    final b = Completer<void>();
    final (starts, warnings) = await start(Future.wait([a.future, b.future]));
    a.complete();
    await Future<void>.delayed(Duration.zero);
    expect(starts(), 0);
    b.complete();
    await Future<void>.delayed(delay * 2);
    expect(starts(), 1);
    expect(warnings, isEmpty);
  });

  test('accepts a future of any type: Future.wait times out', () async {
    final a = Completer<void>();
    final (starts, warnings) = await start(Future.wait([a.future]));
    await Future<void>.delayed(delay * 2);
    expect(starts(), 1);
    expect(warnings, [contains('Window shown not seen')]);
  });

  test('startWhenShown runs the startup once, on the shown event', () async {
    final shown = Completer<void>();
    var runs = 0;
    final started = startWhenShown(Future.wait([shown.future]), () async {
      runs++;
    }, delay: delay);
    await Future<void>.delayed(Duration.zero);
    expect(runs, 0);
    shown.complete();
    await started;
    expect(runs, 1);
  });

  test('startWhenShown runs the startup once when the event is late', () async {
    final shown = Completer<void>();
    var runs = 0;
    await startWhenShown(Future.wait([shown.future]), () async {
      runs++;
    }, delay: delay);
    shown.complete();
    await Future<void>.delayed(delay * 2);
    expect(runs, 1);
  });
}
