import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/state/infra/foreground.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/ui/common/action_dialog.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/shell/tasks_zone.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart' show LibraryId;

import 'foreground_shell.dart';

/// The dialog that starts a foreground action.
void main() {
  late ProviderContainer container;
  late Completer<void> end;
  late ValueNotifier<bool> shown;
  late FocusNode ask;
  late Future<void> Function() action;
  var runs = 0;

  /// What the caller got: the result, or the failure.
  late List<Object> outcomes;

  setUp(() {
    container = ProviderContainer();
    shown = ValueNotifier(true);
    ask = FocusNode();
    action = () => holdTask(container, end.future);
    runs = 0;
    outcomes = [];
    addTearDown(() {
      container.dispose();
      shown.dispose();
      ask.dispose();
    });
  });

  Future<void> confirm(BuildContext context) async {
    try {
      outcomes.add(
        await confirmAction(
          context,
          title: 'Sure?',
          content: 'It is long.',
          action: 'Do it',
          run: () {
            runs++;
            return action();
          },
        ),
      );
    } on Object catch (e) {
      outcomes.add(e);
    }
  }

  /// Opens the dialog from a button of the page, removed when not [shown].
  Future<void> open(WidgetTester tester) async {
    // In the test, for its fake clock.
    end = Completer<void>();
    await pumpShell(
      tester,
      container,
      ValueListenableBuilder(
        valueListenable: shown,
        builder: (_, visible, _) => visible
            ? Builder(
                builder: (context) => TextButton(
                  focusNode: ask,
                  onPressed: () => confirm(context),
                  child: const Text('Ask'),
                ),
              )
            : const SizedBox(),
      ),
    );
    ask.requestFocus();
    await tester.pump();
    await tester.tap(find.text('Ask'));
    await transition(tester);
  }

  final dialog = find.byType(ConfirmDialog);
  bool busy(WidgetTester tester) => tester.widget<ConfirmDialog>(dialog).busy;

  Future<void> tapAction(WidgetTester tester) async {
    await tester.tap(find.text('Do it'));
    await tester.pump();
  }

  testWidgets('stays open and busy until the action ends', (tester) async {
    await open(tester);
    expect(busy(tester), isFalse);
    await tester.tap(find.text('Do it'));
    await tester.tap(find.text('Do it'), warnIfMissed: false);
    await transition(tester);
    expect(runs, 1);
    expect(busy(tester), isTrue);
    expect(outcomes, isEmpty);

    end.complete();
    await transition(tester);
    expect(dialog, findsNothing);
    expect(outcomes, [true]);
    expect(ask.hasFocus, isTrue);
  });

  testWidgets('nothing closes it nor starts it again while busy', (
    tester,
  ) async {
    // No task: the dialog alone holds.
    action = () => end.future;
    await open(tester);
    await tapAction(tester);
    for (final attempt in [
      () => tester.tap(find.text('Cancel'), warnIfMissed: false),
      () => tester.tapAt(const Offset(5, 5)),
      () => tester.sendKeyEvent(LogicalKeyboardKey.escape),
      () => tester.sendKeyEvent(LogicalKeyboardKey.enter),
    ]) {
      await attempt();
      await transition(tester);
      // The same dialog: another one would not be in progress.
      expect(dialog, findsOne);
      expect(busy(tester), isTrue);
    }
    expect(runs, 1);
    end.complete();
    await transition(tester);
    expect(outcomes, [true]);
  });

  testWidgets('closes when the popup shows', (tester) async {
    await open(tester);
    await tapAction(tester);
    await tester.pump(foregroundPopupDelay);
    await transition(tester);
    expect(dialog, findsNothing);
    expect(find.byType(AlertDialog), findsOne, reason: 'the popup');
    expect(outcomes, isEmpty, reason: 'the action still runs');

    end.complete();
    await transition(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(outcomes, [true]);
    expect(ask.hasFocus, isTrue);
  });

  for (final afterPopup in [false, true]) {
    final when = afterPopup ? 'after' : 'before';
    testWidgets('gives the failure $when the popup', (tester) async {
      await open(tester);
      await tapAction(tester);
      if (afterPopup) await tester.pump(foregroundPopupDelay);
      end.completeError('boom');
      await transition(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(outcomes, ['boom']);
    });
  }

  for (final (name, cancel) in [
    ('its button', (WidgetTester t) => t.tap(find.text('Cancel'))),
    ('Escape', (WidgetTester t) => t.sendKeyEvent(LogicalKeyboardKey.escape)),
    ('a click outside', (WidgetTester t) => t.tapAt(const Offset(5, 5))),
  ]) {
    testWidgets('is cancelled with $name, nothing run', (tester) async {
      await open(tester);
      await cancel(tester);
      await transition(tester);
      expect(dialog, findsNothing);
      expect(runs, 0);
      expect(outcomes, [false]);
    });
  }

  testWidgets('gives the cancellation of the task', (tester) async {
    const band = LibraryId('band');
    final held = Completer<void>();
    final turn = container
        .read(libraryTurnsProvider)
        .run(band, () => held.future);
    final tasks = container.read(tasksProvider.notifier);
    action = () => tasks.run(
      (_) => 'Queued',
      (_) async {},
      foreground: true,
      quiet: true,
      library: band,
    );
    await open(tester);
    await tapAction(tester);
    tasks.cancel(container.read(tasksProvider).single.id);
    await transition(tester);
    expect(dialog, findsNothing);
    expect(outcomes.single, isA<TaskCancelled>());
    held.complete();
    await turn;
  });

  testWidgets('closes under what is open over it', (tester) async {
    action = () => end.future;
    await open(tester);
    await tapAction(tester);
    unawaited(
      showGlassDialog<void>(
        appNavigatorKey.currentContext!,
        (_) => const AlertDialog(title: Text('Question')),
      ),
    );
    await transition(tester);
    end.complete();
    await transition(tester);
    expect(dialog, findsNothing);
    expect(find.text('Question'), findsOne);
    expect(outcomes, [true]);
  });

  testWidgets('runs the action when the view that asked is gone', (
    tester,
  ) async {
    await open(tester);
    shown.value = false;
    await tester.pump();
    await tapAction(tester);
    end.complete();
    await transition(tester);
    expect(outcomes, [true]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hands the value collected to the action', (tester) async {
    await pumpShell(tester, container, const SizedBox());
    final result = showActionDialog<int, String>(
      appNavigatorKey.currentContext!,
      (_, {required busy, required onConfirm}) => AlertDialog(
        content: TextButton(
          onPressed: () => onConfirm(3),
          child: const Text('Three'),
        ),
      ),
      (value) async => 'got $value',
    );
    await transition(tester);
    await tester.tap(find.text('Three'));
    await transition(tester);
    expect(await result, 'got 3');
  });
}
