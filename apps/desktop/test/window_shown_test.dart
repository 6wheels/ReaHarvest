import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:reaharvest/window_shown.dart';

void main() {
  const delay = Duration(milliseconds: 20);

  /// Runs [shownOrLate] on [shown], counting the starts and the warnings.
  Future<(int Function(), List<String>)> start(Future<void> shown) async {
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
}
