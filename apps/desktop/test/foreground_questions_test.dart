import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/state/infra/foreground.dart';
import 'package:reaharvest/state/migration_actions.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/window_behavior.dart';
import 'package:reaharvest/ui/dialogs/error_dialog.dart';
import 'package:reaharvest/ui/shell/cancel_task_dialog.dart';
import 'package:reaharvest/ui/shell/progress_popup.dart';
import 'package:reaharvest/ui/shell/quit_dialog.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart' hide Title;
import 'package:reaharvest_library/reaharvest_library.dart';

import 'foreground_shell.dart';
import 'helpers.dart';

/// What must be answered while a foreground task waits for its popup.
void main() {
  late ProviderContainer container;
  late FakeShell shell;
  late Completer<void> end;
  late Future<void> held;
  final popup = find.byType(ProgressPopup);

  setUp(() {
    shell = FakeShell();
    container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(identity: const LocalIdentity(MemberId('M'), 'Alice')),
        ),
        settingsProvider.overrideWith(MemorySettings.new),
        logFolderProvider.overrideWithValue('/data/logs'),
        windowShellProvider.overrideWithValue(shell),
        quitConfirmerProvider.overrideWithValue(confirmQuit),
      ],
    );
    addTearDown(container.dispose);
  });

  /// Shows the shell, a foreground task waiting for its popup.
  Future<void> wait(
    WidgetTester tester, [
    Widget home = const SizedBox(),
  ]) async {
    // In the test, for its fake clock.
    end = Completer<void>();
    await pumpShell(tester, container, home);
    held = holdTask(container, end.future, cancellable: true);
    await tester.pump();
    expect(popup, findsNothing);
  }

  /// Whether the top route has the focus: not the popup under it.
  bool questionHasFocus() => ModalRoute.of(primaryFocus!.context!)!.isCurrent;

  Future<void> finish(WidgetTester tester) async {
    end.complete();
    await transition(tester);
    expect(popup, findsNothing);
    expect(container.read(foregroundPhaseProvider), ForegroundPhase.free);
  }

  testWidgets('the quit question shows over the popup, back to it', (
    tester,
  ) async {
    await wait(tester);
    final quitting = container.read(windowBehaviorProvider).quit();
    await transition(tester);
    expect(popup, findsOne);
    // With the keyboard: the first button.
    expect(questionHasFocus(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await transition(tester);
    await quitting;
    expect(find.byType(QuitDialog), findsNothing);
    expect(popup, findsOne);
    expect(shell.calls, ['show']);

    // Back to the popup, which answers to the keyboard.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await transition(tester);
    expect(find.byType(CancelTaskDialog), findsOne);
    await finish(tester);
  });

  testWidgets('the quit question stays when the task ends under it', (
    tester,
  ) async {
    await wait(tester);
    final quitting = container.read(windowBehaviorProvider).quit();
    await transition(tester);
    await finish(tester);
    expect(find.byType(QuitDialog), findsOne);
    await tester.tap(find.text('Cancel the tasks and quit'));
    await transition(tester);
    await quitting;
    expect(shell.calls, ['show', 'destroy']);
  });

  testWidgets('no popup opens after the question without a task', (
    tester,
  ) async {
    await wait(tester);
    final quitting = container.read(windowBehaviorProvider).quit();
    await transition(tester);
    await finish(tester);
    await tester.tap(find.text('Keep running'));
    await transition(tester);
    await quitting;
    expect(popup, findsNothing);
    expect(find.byType(QuitDialog), findsNothing);
  });

  group('another task follows while a question is open', () {
    late FocusNode focus;
    var acted = 0;

    setUp(() {
      focus = FocusNode();
      acted = 0;
      addTearDown(focus.dispose);
    });

    /// Opens a question with [open] over a page that has the focus, then
    /// ends its task: another one follows, at once or [later].
    Future<void> follow(
      WidgetTester tester,
      void Function() open, {
      required bool later,
    }) async {
      await wait(
        tester,
        TextButton(
          focusNode: focus,
          onPressed: () => acted++,
          child: const Text('Act'),
        ),
      );
      focus.requestFocus();
      open();
      await transition(tester);
      expect(popup, findsOne);

      final next = Completer<void>();
      void start() =>
          held = holdTask(container, next.future, cancellable: true);
      if (later) {
        // The delay already spent is forgotten.
        end.complete();
        await transition(tester);
        start();
      } else {
        unawaited(held.then((_) => start()));
        end.complete();
        await tester.idle();
      }
      end = next;
      await tester.pump();
      expect(popup, findsNothing);
      expect(questionHasFocus(), isTrue);
    }

    /// Expects the popup of the task still running once the question is
    /// closed, the page never usable in between.
    Future<void> expectPopup(WidgetTester tester) async {
      await tester.idle();
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.tap(find.text('Act'), warnIfMissed: false);
        expect(acted, 0);
        await transition(tester);
      }
      expect(popup, findsOne);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await transition(tester);
      expect(find.byType(CancelTaskDialog), findsOne);
      await finish(tester);
      await tester.tap(find.text('Act'));
      expect(acted, 1, reason: 'free again');
    }

    void quit() => container.read(windowBehaviorProvider).quit();

    for (final (name, open, question, close) in [
      ('quit question', quit, QuitDialog, 'Keep running'),
      (
        'unexpected error',
        () => showErrorDialog('boom', null),
        ErrorDialog,
        'Close',
      ),
    ]) {
      for (final later in [false, true]) {
        final when = later ? 'later' : 'at once';

        testWidgets('$name closed with the keyboard, the task $when', (
          tester,
        ) async {
          await follow(tester, open, later: later);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await expectPopup(tester);
          expect(find.byType(question), findsNothing);
        });

        testWidgets('$name closed with the mouse, the task $when', (
          tester,
        ) async {
          await follow(tester, open, later: later);
          // As long as it takes.
          await tester.pump(foregroundPopupDelay * 2);
          await transition(tester);
          expect(popup, findsNothing);
          await tester.tap(find.text(close));
          await expectPopup(tester);
          expect(find.byType(question), findsNothing);
        });
      }
    }

    testWidgets('and the key that closed the question is still held', (
      tester,
    ) async {
      await follow(tester, quit, later: true);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await transition(tester);
      expect(popup, findsOne);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
      await transition(tester);
      expect(find.byType(CancelTaskDialog), findsNothing);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await finish(tester);
    });

    testWidgets('and the question is removed, not answered', (tester) async {
      await follow(tester, quit, later: true);
      final context = tester.element(find.byType(QuitDialog));
      Navigator.of(context).removeRoute(ModalRoute.of(context)!);
      await expectPopup(tester);
    });
  });

  testWidgets('an unexpected error shows over the popup', (tester) async {
    await wait(tester);
    showErrorDialog('boom', null);
    await transition(tester);
    expect(popup, findsOne);
    expect(find.byType(ErrorDialog), findsOne);
    expect(questionHasFocus(), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await transition(tester);
    expect(find.byType(ErrorDialog), findsNothing);
    expect(popup, findsOne);
    await finish(tester);
  });

  testWidgets('an error raised by a build shows after the frame', (
    tester,
  ) async {
    final broken = ValueNotifier(false);
    addTearDown(broken.dispose);
    await wait(
      tester,
      ValueListenableBuilder(
        valueListenable: broken,
        builder: (_, fails, _) =>
            fails ? throw StateError('broken') : const SizedBox(),
      ),
    );
    final report = FlutterError.onError;
    FlutterError.onError = (d) => showErrorDialog(d.exception, d.stack);
    broken.value = true;
    await tester.pump();
    FlutterError.onError = report;
    broken.value = false;
    await transition(tester);
    expect(find.byType(ErrorDialog), findsOne);
    expect(popup, findsOne);
    await tester.tap(find.text('Close'));
    await transition(tester);
    await finish(tester);
  });

  testWidgets('an undo offered waits under the popup', (tester) async {
    await wait(tester);
    container.read(interruptedFixesProvider.notifier).offer((
      library: const LibraryId('band'),
      source: RootKind.workspace,
      name: 'Band',
      path: 'Artist/Song',
    ));
    await transition(tester);
    await tester.tap(find.text('Later'), warnIfMissed: false);
    await transition(tester);
    expect(find.text('Later'), findsOne, reason: 'blocked');
    await tester.pump(foregroundPopupDelay);
    await transition(tester);
    expect(popup, findsOne);
    await finish(tester);
    await tester.tap(find.text('Later'));
    await transition(tester);
    expect(find.text('Later'), findsNothing);
    expect(container.read(interruptedFixesProvider), isEmpty);
  });
}
