import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reaharvest/state/infra/foreground.dart';
import 'package:reaharvest/state/tasks.dart';

import 'foreground_shell.dart';

/// When the popup of a foreground task shows. `testWidgets` for its fake
/// clock only.
void main() {
  late ProviderContainer container;
  late List<ForegroundPhase> phases;

  setUp(() {
    container = ProviderContainer();
    phases = [];
    container.listen(foregroundPhaseProvider, (_, p) => phases.add(p));
    addTearDown(container.dispose);
  });

  ForegroundPhase phase() => container.read(foregroundPhaseProvider);
  const almost = Duration(milliseconds: 999);
  const rest = Duration(milliseconds: 1);

  testWidgets('waits one second, then shows the popup', (tester) async {
    final end = Completer<void>();
    final running = holdTask(container, end.future);
    expect(phase(), ForegroundPhase.waiting, reason: 'at once');
    await tester.pump(almost);
    expect(phase(), ForegroundPhase.waiting);
    await tester.pump(rest);
    expect(phase(), ForegroundPhase.popup);
    end.complete();
    await running;
    expect(phase(), ForegroundPhase.free);
    await tester.pump(Duration.zero);
  });

  testWidgets('never shows the popup of a task ended by then', (tester) async {
    final end = Completer<void>();
    final running = holdTask(container, end.future);
    await tester.pump(almost);
    end.complete();
    await running;
    await tester.pump(foregroundPopupDelay * 2);
    expect(phases, [ForegroundPhase.waiting, ForegroundPhase.free]);
  });

  testWidgets('is free as soon as the last task ends', (tester) async {
    // Watched too: it is notified in its own time.
    final locked = <bool>[];
    container.listen(foregroundLockedProvider, (_, l) => locked.add(l));
    final ends = [Completer<void>(), Completer<void>()];
    final running = [for (final e in ends) holdTask(container, e.future)];
    await tester.pump(Duration.zero);
    ends.first.complete();
    await running.first;
    expect(phase(), ForegroundPhase.waiting, reason: 'one left');
    ends.last.complete();
    await running.last;
    expect(phases.last, ForegroundPhase.free);
    await tester.pump(Duration.zero);
    expect(locked, [true, false]);
  });

  testWidgets('tasks following each other wait once', (tester) async {
    const half = Duration(milliseconds: 500);
    final ends = [for (var i = 0; i < 3; i++) Completer<void>()];
    final all = () async {
      for (final end in ends) {
        await holdTask(container, end.future);
      }
    }();
    await tester.pump(half);
    ends[0].complete();
    await tester.pump(half);
    expect(phase(), ForegroundPhase.popup, reason: 'the second one');
    phases.clear();
    ends[1].complete();
    await tester.idle();
    expect(phases, [ForegroundPhase.free, ForegroundPhase.popup]);
    ends[2].complete();
    await all;
    await tester.pump(Duration.zero);

    // Later, another one waits again.
    final end = Completer<void>();
    final running = holdTask(container, end.future);
    expect(phase(), ForegroundPhase.waiting);
    end.complete();
    await running;
    await tester.pump(Duration.zero);
  });

  testWidgets('shows the popup at once on demand, while waiting only', (
    tester,
  ) async {
    void showNow() =>
        container.read(foregroundPhaseProvider.notifier).showNow();
    showNow();
    expect(phase(), ForegroundPhase.free);
    final end = Completer<void>();
    final running = holdTask(container, end.future);
    showNow();
    expect(phase(), ForegroundPhase.popup);
    showNow();
    await tester.pump(foregroundPopupDelay);
    expect(phases, [ForegroundPhase.waiting, ForegroundPhase.popup]);
    end.complete();
    await running;
    await tester.pump(Duration.zero);
  });

  group('a question', () {
    ForegroundPhaseNotifier notifier() =>
        container.read(foregroundPhaseProvider.notifier);

    testWidgets('open spares the wait of the next task, until all are closed', (
      tester,
    ) async {
      final answers = [Completer<int>(), Completer<int>()];
      final asked = [for (final a in answers) notifier().ask(() => a.future)];
      expect(phase(), ForegroundPhase.free, reason: 'no task');
      final end = Completer<void>();
      final running = holdTask(container, end.future);
      expect(phase(), ForegroundPhase.popup);

      phases.clear();
      answers[0].complete(1);
      expect(await asked[0], 1);
      expect(notifier().isAsking, isTrue);
      expect(phases, isEmpty);
      answers[1].complete(2);
      expect(await asked[1], 2);
      expect(notifier().isAsking, isFalse);
      expect(phases, [ForegroundPhase.popup], reason: 'told again');

      end.complete();
      await running;
      expect(phase(), ForegroundPhase.free);
      await tester.pump(Duration.zero);

      // The next one waits again.
      final last = Completer<void>();
      final waiting = holdTask(container, last.future);
      expect(phase(), ForegroundPhase.waiting);
      last.complete();
      await waiting;
      await tester.pump(Duration.zero);
    });

    testWidgets('that fails is forgotten', (tester) async {
      for (final fail in <Future<void> Function()>[
        () => throw StateError('at once'),
        () async => throw StateError('later'),
      ]) {
        await expectLater(notifier().ask(fail), throwsStateError);
        expect(notifier().isAsking, isFalse);
      }
    });

    testWidgets('open when the application ends does nothing more', (
      tester,
    ) async {
      final answer = Completer<int>();
      final asked = notifier().ask(() => answer.future);
      container.dispose();
      answer.complete(1);
      expect(await asked, 1);
    });
  });

  testWidgets('ignores the background tasks', (tester) async {
    final end = Completer<void>();
    final running = container
        .read(tasksProvider.notifier)
        .run((_) => 'Scan', (_) => end.future);
    await tester.pump(foregroundPopupDelay);
    end.complete();
    await running;
    expect(phases, isEmpty);
  });

  testWidgets('leaves no timer once disposed', (tester) async {
    final end = Completer<void>();
    unawaited(holdTask(container, end.future));
    expect(phase(), ForegroundPhase.waiting);
    // A timer left would fail the test at its end.
    container.dispose();
  });
}
