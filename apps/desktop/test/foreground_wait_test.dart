import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/state/infra/foreground.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/shell/cancel_task_dialog.dart';
import 'package:reaharvest/ui/shell/progress_popup.dart';
import 'package:reaharvest/ui/shell/tasks_zone.dart';

import 'foreground_shell.dart';

/// The interface while a foreground task waits for its popup.
void main() {
  late ProviderContainer container;
  late Completer<void> end;
  late FocusNode field;
  late FocusNode start;
  late FocusNode zone;
  var started = 0;
  var others = 0;
  var shortcuts = 0;
  var builds = 0;

  /// The action of the page: a foreground task held until [end].
  void act() {
    started++;
    unawaited(holdTask(container, end.future));
  }

  setUp(() {
    container = ProviderContainer();
    field = FocusNode();
    start = FocusNode();
    zone = FocusNode();
    started = others = shortcuts = builds = 0;
    addTearDown(() {
      container.dispose();
      field.dispose();
      start.dispose();
      zone.dispose();
    });
  });

  Future<void> pump(WidgetTester tester) {
    // In the test, for its fake clock.
    end = Completer<void>();
    return pumpShell(
      tester,
      container,
      CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.f2): () => shortcuts++,
        },
        child: Column(
          children: [
            Builder(
              builder: (_) {
                builds++;
                return TextField(focusNode: field);
              },
            ),
            TextButton(
              focusNode: start,
              onPressed: act,
              child: const Text('Start'),
            ),
            TextButton(onPressed: () => others++, child: const Text('Other')),
          ],
        ),
      ),
      zone: Column(
        children: [
          const TasksZone(),
          TextButton(
            focusNode: zone,
            onPressed: () => others++,
            child: const Text('Zone'),
          ),
        ],
      ),
    );
  }

  Future<void> finish(WidgetTester tester) async {
    end.complete();
    await transition(tester);
    expect(container.read(foregroundPhaseProvider), ForegroundPhase.free);
  }

  testWidgets('a second click before the next frame does nothing', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Start'));
    await tester.tap(find.text('Start'), warnIfMissed: false);
    expect(started, 1);
    await finish(tester);
    await tester.tap(find.text('Other'));
    expect(others, 1, reason: 'free again');
  });

  testWidgets('clicks do nothing in the page, a dialog and the tasks zone', (
    tester,
  ) async {
    await pump(tester);
    unawaited(
      showGlassDialog<void>(
        appNavigatorKey.currentContext!,
        (_) => AlertDialog(
          content: TextButton(
            onPressed: () => others++,
            child: const Text('In dialog'),
          ),
        ),
      ),
    );
    await transition(tester);
    act();
    for (final text in ['In dialog', 'Zone']) {
      await tester.tap(find.text(text), warnIfMissed: false);
    }
    // Outside of the dialog: it stays open.
    await tester.tapAt(const Offset(5, 5));
    await transition(tester);
    for (final text in ['In dialog', 'Zone']) {
      await tester.tap(find.text(text), warnIfMissed: false);
    }
    expect(others, 0);
    await finish(tester);
    await tester.tap(find.text('In dialog'));
    await tester.tap(find.text('Zone'));
    expect(others, 2);
  });

  testWidgets('keys, shortcuts and typed text do nothing', (tester) async {
    await pump(tester);
    field.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    expect(shortcuts, 1);
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.keyA), isFalse);

    act();
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    expect(shortcuts, 1);
    // Handled: the engine gives no text to the field.
    expect(await tester.sendKeyEvent(LogicalKeyboardKey.keyA), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(field.hasFocus, isTrue);

    await finish(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.f2);
    expect(shortcuts, 2);
  });

  testWidgets('the key held since the start does nothing by its repeats', (
    tester,
  ) async {
    await pump(tester);
    start.requestFocus();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    expect(started, 1);
    await finish(tester);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    expect(started, 1, reason: 'still held');

    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    end = Completer<void>();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(started, 2, reason: 'pressed again');
    await finish(tester);
  });

  testWidgets('a key pressed during the wait does nothing by its repeats', (
    tester,
  ) async {
    await pump(tester);
    start.requestFocus();
    await tester.pump();
    act();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await finish(tester);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    expect(started, 1);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  });

  testWidgets('the focus stays in the page, back after the popup', (
    tester,
  ) async {
    await pump(tester);
    field.requestFocus();
    await tester.pump();
    act();
    await tester.tap(find.text('Other'), warnIfMissed: false);
    await transition(tester);
    expect(field.hasFocus, isTrue);

    await tester.pump(foregroundPopupDelay);
    await transition(tester);
    expect(find.byType(AlertDialog), findsOne);
    expect(field.hasFocus, isFalse, reason: 'in the popup');
    await finish(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(field.hasFocus, isTrue);
  });

  testWidgets('the focus stays in the tasks zone while waiting', (
    tester,
  ) async {
    await pump(tester);
    zone.requestFocus();
    await tester.pump();
    act();
    await transition(tester);
    expect(zone.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(others, 0);
    await finish(tester);
    expect(zone.hasFocus, isTrue);
  });

  testWidgets('the popup keeps the focus out of the tasks zone', (
    tester,
  ) async {
    await pump(tester);
    act();
    await tester.pump(foregroundPopupDelay);
    await transition(tester);
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(zone.hasFocus, isFalse);
    }
    await finish(tester);
  });

  group('before the first frame of the popup', () {
    /// Enter, then a click, on the button that has the focus in the page.
    Future<void> again(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(started, 1, reason: 'key');
      await tester.tap(find.text('Start'), warnIfMissed: false);
      expect(started, 1, reason: 'click');
    }

    Future<void> begin(WidgetTester tester) async {
      await pump(tester);
      start.requestFocus();
      await tester.pump();
    }

    for (final (name, show) in [
      (
        'after the delay',
        (WidgetTester t) => t.binding.delayed(foregroundPopupDelay),
      ),
      (
        'shown at once',
        (WidgetTester _) async =>
            container.read(foregroundPhaseProvider.notifier).showNow(),
      ),
    ]) {
      testWidgets('the action does not start again, $name', (tester) async {
        await begin(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(started, 1);
        await show(tester);
        expect(container.read(foregroundPhaseProvider), ForegroundPhase.popup);
        await again(tester);
        await transition(tester);
        expect(find.byType(ProgressPopup), findsOne);
        await finish(tester);
      });
    }

    testWidgets('the action does not start again between two tasks', (
      tester,
    ) async {
      await begin(tester);
      final next = Completer<void>();
      started++;
      unawaited(
        holdTask(
          container,
          end.future,
        ).then((_) => holdTask(container, next.future)),
      );
      await tester.pump(foregroundPopupDelay);
      await transition(tester);
      end.complete();
      await tester.idle();
      expect(container.read(foregroundPhaseProvider), ForegroundPhase.popup);
      await again(tester);
      await transition(tester);
      expect(find.byType(ProgressPopup), findsOne);
      end = next;
      await finish(tester);
    });

    testWidgets('nor when the popup moves to another running task', (
      tester,
    ) async {
      await begin(tester);
      final next = Completer<void>();
      act();
      unawaited(holdTask(container, next.future, cancellable: true));
      await tester.pump(foregroundPopupDelay);
      await transition(tester);
      final popup = find.byType(ProgressPopup);
      end.complete();
      await tester.idle();
      await again(tester);
      await transition(tester);
      expect(popup, findsOne);

      // The popup and its confirmation answer to the keyboard.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await transition(tester);
      expect(find.byType(CancelTaskDialog), findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await transition(tester);
      expect(find.byType(CancelTaskDialog), findsNothing);
      expect(popup, findsOne);
      end = next;
      await finish(tester);
    });
  });

  testWidgets('the wait does not rebuild the page', (tester) async {
    await pump(tester);
    final before = builds;
    act();
    await transition(tester);
    await finish(tester);
    expect(builds, before);
    expect(container.read(tasksProvider).single.state, TaskState.done);
  });
}
