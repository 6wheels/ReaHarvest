import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reaharvest/state/infra/reaper_gate.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/state/tasks.dart';

void main() {
  late ProviderContainer container;

  /// Answers of the check, in order.
  late List<Future<ReaperStatus> Function()> answers;

  ReaperGate gate() => container.read(reaperGateProvider.notifier);
  ReaperWait? wait([int id = 0]) => container.read(reaperGateProvider)[id];
  (ReaperStatus?, bool, bool) shown() {
    final ReaperWait(:status, :checking, :retried) = wait()!;
    return (status, checking, retried);
  }

  void answer(List<ReaperStatus> statuses) =>
      answers = [for (final s in statuses) () async => s];

  setUp(() {
    container = ProviderContainer(
      overrides: [
        reaperStatusProvider.overrideWithValue(() => answers.removeAt(0)()),
      ],
    );
    addTearDown(container.dispose);
  });

  /// The answers of [waits] waits, one after the other, in one task.
  Future<List<bool>> start({int waits = 1, bool cancellable = true}) {
    final allowed = <bool>[];
    return container
        .read(tasksProvider.notifier)
        .run((l10n) => 'Change', (task) async {
          for (var i = 0; i < waits; i++) {
            allowed.add(await gate().waitUntilClosed(task));
          }
        }, cancellable: cancellable)
        .then((_) => allowed);
  }

  test('REAPER closed: writes without a question', () async {
    answer([ReaperStatus.notRunning]);
    final asked = <bool>[];
    container.listen(
      reaperGateProvider,
      (_, waits) => asked.addAll(waits.values.map((w) => w.isAsked)),
    );
    expect(await start(), [true]);
    expect(asked, everyElement(isFalse));
    expect(wait(), isNull);
  });

  test('REAPER running: asks until a retry finds it closed', () async {
    answer([
      ReaperStatus.running,
      ReaperStatus.running,
      ReaperStatus.notRunning,
    ]);
    final change = start();
    await pumpEventQueue();
    expect(shown(), (ReaperStatus.running, false, false));
    await gate().retry(0);
    expect(shown(), (ReaperStatus.running, false, true));
    // Never confirmed while it is detected.
    gate().confirmClosed(0);
    expect(shown(), (ReaperStatus.running, false, true));
    await gate().retry(0);
    expect(await change, [true]);
    expect(wait(), isNull);
  });

  test('a check that fails is unknown', () async {
    answers = [() async => throw StateError('no command')];
    final change = start();
    await pumpEventQueue();
    expect(shown(), (ReaperStatus.unknown, false, false));
    gate().cancel(0);
    expect(await change, [false]);
  });

  test('a confirmation holds for its task only', () async {
    answer(List.filled(3, ReaperStatus.unknown));
    final change = start(waits: 2);
    await pumpEventQueue();
    gate().confirmClosed(0);
    // Its second wait is not asked again.
    expect(await change, [true, true]);

    final other = start();
    await pumpEventQueue();
    expect(wait(1)!.status, ReaperStatus.unknown);
    gate().cancel(1);
    expect(await other, [false]);
  });

  test('a confirmation does not hold once REAPER is detected', () async {
    answer([ReaperStatus.unknown, ReaperStatus.running]);
    final change = start(waits: 2);
    await pumpEventQueue();
    gate().confirmClosed(0);
    await pumpEventQueue();
    expect(shown(), (ReaperStatus.running, false, false));
    gate().cancel(0);
    expect(await change, [true, false]);
  });

  test('a running check refuses a retry and a confirmation, not a '
      'cancel', () async {
    final check = Completer<ReaperStatus>();
    answers = [() async => ReaperStatus.unknown, () => check.future];
    final change = start(cancellable: false);
    await pumpEventQueue();
    final retry = gate().retry(0);
    expect(shown(), (ReaperStatus.unknown, true, false));
    // A second check would find no answer left.
    await gate().retry(0);
    gate().confirmClosed(0);
    expect(shown(), (ReaperStatus.unknown, true, false));
    gate().cancel(0);
    expect(await change, [false]);
    // The late answer changes nothing.
    check.complete(ReaperStatus.running);
    await retry;
    expect(wait(), isNull);
  });

  test('a cancelled task stops waiting', () async {
    answer([ReaperStatus.running]);
    final change = start();
    await pumpEventQueue();
    container.read(tasksProvider.notifier).cancel(0);
    expect(await change, [false]);
    expect(wait(), isNull);
  });

  test('an application closed during a check or a question does not go '
      'on', () async {
    for (final checking in [true, false]) {
      final check = Completer<ReaperStatus>();
      answers = [() => check.future];
      final closed = ProviderContainer(
        overrides: [
          reaperStatusProvider.overrideWithValue(() => answers.removeAt(0)()),
        ],
      );
      final gate = closed.read(reaperGateProvider.notifier);
      var ended = false;
      unawaited(
        closed
            .read(tasksProvider.notifier)
            .run((l10n) => 'Change', gate.waitUntilClosed)
            .then((_) => ended = true),
      );
      if (!checking) check.complete(ReaperStatus.running);
      await pumpEventQueue();
      closed.dispose();
      if (checking) check.complete(ReaperStatus.notRunning);
      gate.cancel(0);
      await pumpEventQueue();
      expect(ended, isFalse);
    }
  });
}
