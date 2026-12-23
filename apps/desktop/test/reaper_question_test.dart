import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/infra/reaper_gate.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/shell/foreground_task_host.dart';
import 'package:reaharvest/ui/shell/tasks_zone.dart' show appNavigatorKey;
import 'package:reaharvest_domain/reaharvest_domain.dart' show LibraryId;

/// The question of the wait for REAPER, in the popup of its task (#328).
void main() {
  const band = LibraryId('band');
  const running = 'REAPER is open';
  const unknown = 'REAPER could not be checked';
  final popup = find.byType(AlertDialog);

  late ProviderContainer container;

  /// The checks asked, each answered by its test.
  late List<Completer<ReaperStatus>> checks;
  late int changes;

  Future<void> pump(WidgetTester tester) async {
    checks = [];
    changes = 0;
    container = ProviderContainer(
      overrides: [
        reaperStatusProvider.overrideWithValue(() {
          checks.add(Completer());
          return checks.last.future;
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: appNavigatorKey,
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => Column(
            children: [
              Expanded(child: child!),
              const ForegroundTaskHost(),
            ],
          ),
          home: const Scaffold(),
        ),
      ),
    );
  }

  /// A change of a project that takes [lasts].
  void change({Duration lasts = Duration.zero, bool cancellable = false}) =>
      unawaited(
        container
            .read(tasksProvider.notifier)
            .run(
              (l10n) => 'Change',
              (task) async {
                final gate = container.read(reaperGateProvider.notifier);
                if (!await gate.waitUntilClosed(task)) {
                  throw const TaskCancelled();
                }
                if (lasts > Duration.zero) await Future<void>.delayed(lasts);
                changes++;
              },
              foreground: true,
              cancellable: cancellable,
              library: band,
            ),
      );

  TaskState state() => container.read(tasksProvider).last.state;

  Future<void> answer(WidgetTester tester, ReaperStatus status) async {
    checks.last.complete(status);
    await tester.pump();
    await tester.pump();
  }

  /// The button labelled [label] of the popup.
  ButtonStyleButton button(WidgetTester tester, String label) => tester.widget(
    find.ancestor(
      of: find.text(label),
      matching: find.bySubtype<ButtonStyleButton>(),
    ),
  );

  /// Shows the question of a change, REAPER being [status].
  Future<void> ask(WidgetTester tester, ReaperStatus status) async {
    await pump(tester);
    change();
    await tester.pump();
    await answer(tester, status);
    await tester.pumpAndSettle();
  }

  testWidgets('shows at once, before the delay of the popup', (tester) async {
    await pump(tester);
    change();
    await tester.pump();
    expect(popup, findsNothing);
    await answer(tester, ReaperStatus.running);
    expect(find.text(running), findsOne);
    expect(container.read(foregroundPopupShownProvider), isTrue);
    // Its delay does not push a second one.
    await tester.pump(reaperCheckPopupDelay);
    await tester.pumpAndSettle();
    expect(popup, findsOne);
  });

  testWidgets('replaces the progress of a task that waited for its turn, and '
      'its cancel confirmation', (tester) async {
    await pump(tester);
    final scan = Completer<void>();
    unawaited(
      container
          .read(tasksProvider.notifier)
          .run((l10n) => 'Scan', (_) => scan.future, library: band),
    );
    change();
    await tester.pump(foregroundPopupDelay);
    await tester.pumpAndSettle();
    expect(find.text('Waiting'), findsOne);
    expect(checks, isEmpty, reason: 'checked in its turn only');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Cancel this action?'), findsOne);

    scan.complete();
    await tester.pump();
    await answer(tester, ReaperStatus.running);
    await tester.pumpAndSettle();
    expect(find.text('Cancel this action?'), findsNothing);
    expect(popup, findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
    expect((changes, state()), (0, TaskState.cancelled));
  });

  testWidgets('a quick action never flashes the popup because of its check', (
    tester,
  ) async {
    await pump(tester);
    const step = Duration(milliseconds: 10);
    Future<void> quiet(Duration time) async {
      for (var t = Duration.zero; t < time; t += step) {
        await tester.pump(step);
        expect(popup, findsNothing);
      }
    }

    // As long as the check of Windows, over the delay of the popup.
    change(lasts: foregroundPopupDelay - step * 2);
    await quiet(foregroundPopupDelay + step * 10);
    expect(container.read(foregroundLockedProvider), isTrue);
    checks.last.complete(ReaperStatus.notRunning);
    await quiet(foregroundPopupDelay * 2);
    expect((changes, state()), (1, TaskState.done));
  });

  testWidgets('a long check, or a long action after it, shows the popup', (
    tester,
  ) async {
    await pump(tester);
    change(lasts: const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(reaperCheckPopupDelay);
    await tester.pump();
    expect(popup, findsOne);
    expect(find.text(running), findsNothing);
    checks.last.complete(ReaperStatus.notRunning);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(popup, findsNothing);

    change(lasts: const Duration(seconds: 1));
    await tester.pump();
    await answer(tester, ReaperStatus.notRunning);
    expect(popup, findsNothing);
    await tester.pump(foregroundPopupDelay);
    await tester.pump();
    expect(popup, findsOne);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
  });

  testWidgets('running: Retry and Cancel only, a failed retry says so', (
    tester,
  ) async {
    await ask(tester, ReaperStatus.running);
    expect(find.text('REAPER is closed, continue'), findsNothing);
    expect(find.text('REAPER is still running.'), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(button(tester, 'Retry').onPressed, isNull);
    expect(button(tester, 'Cancel').onPressed, isNotNull);
    await answer(tester, ReaperStatus.running);
    expect(find.text('REAPER is still running.'), findsOne);
    expect((changes, checks.length), (0, 2));

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await answer(tester, ReaperStatus.notRunning);
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
    expect((changes, state()), (1, TaskState.done));
  });

  testWidgets('unknown: a confirmation runs the change', (tester) async {
    await ask(tester, ReaperStatus.unknown);
    expect(find.text(unknown), findsOne);
    expect(find.text('The check failed again.'), findsNothing);
    const confirm = 'REAPER is closed, continue';

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(button(tester, 'Retry').onPressed, isNull);
    expect(button(tester, confirm).onPressed, isNull);
    expect(button(tester, 'Cancel').onPressed, isNotNull);
    await answer(tester, ReaperStatus.unknown);
    expect(find.text('The check failed again.'), findsOne);
    expect(changes, 0);

    await tester.tap(find.text(confirm));
    await tester.pumpAndSettle();
    expect(popup, findsNothing);
    expect((changes, state()), (1, TaskState.done));
  });

  testWidgets('the keyboard: Retry has the focus, back after a check', (
    tester,
  ) async {
    await ask(tester, ReaperStatus.running);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(checks, hasLength(2));
    await answer(tester, ReaperStatus.unknown);
    await tester.pumpAndSettle();
    expect(find.text(unknown), findsOne);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(checks, hasLength(3));
  });

  for (final (name, status, answerQuestion) in [
    (
      'a confirmation by mouse',
      ReaperStatus.unknown,
      (WidgetTester tester) =>
          tester.tap(find.text('REAPER is closed, continue')),
    ),
    (
      'a confirmation by keyboard',
      ReaperStatus.unknown,
      (WidgetTester tester) async {
        // From Retry, back to the confirmation.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      },
    ),
    (
      'a retry that finds REAPER closed',
      ReaperStatus.running,
      (WidgetTester tester) async {
        await tester.tap(find.text('Retry'));
        await tester.pump();
        await answer(tester, ReaperStatus.notRunning);
      },
    ),
  ]) {
    testWidgets('Escape asks to cancel the task that goes on after $name', (
      tester,
    ) async {
      await pump(tester);
      change(lasts: const Duration(minutes: 1), cancellable: true);
      await tester.pump();
      await answer(tester, status);
      // The transition of the popup: its question was shown at once.
      await tester.pump(const Duration(seconds: 1));

      await answerQuestion(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Retry'), findsNothing);
      expect(state(), TaskState.running);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Cancel this action?'), findsOne);
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect((changes, state()), (1, TaskState.done));
    });
  }

  testWidgets('Escape cancels, without a confirmation, even during a check', (
    tester,
  ) async {
    for (final checking in [false, true]) {
      await ask(tester, ReaperStatus.running);
      if (checking) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(button(tester, 'Retry').onPressed, isNull);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      expect((changes, state()), (0, TaskState.cancelled));
      await tester.pumpWidget(const SizedBox());
    }
  });
}
