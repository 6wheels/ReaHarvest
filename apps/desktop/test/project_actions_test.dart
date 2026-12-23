import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/common/project_actions.dart';

/// What the button under test observed.
class Probe {
  var changes = 0;
  final results = <bool>[];
}

/// Pumps a button running [runProjectChange] with a REAPER state that
/// answers [answers] in order, then "not running", and taps it.
Future<void> pumpChange(
  WidgetTester tester,
  Probe probe,
  List<Future<ReaperStatus>> answers,
) async {
  final queue = [...answers];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reaperStatusProvider.overrideWithValue(
          () => queue.isEmpty
              ? Future.value(ReaperStatus.notRunning)
              : queue.removeAt(0),
        ),
      ],
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () async => probe.results.add(
              await runProjectChange(context, ref, () async => probe.changes++),
            ),
            child: const Text('Change'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Change'));
  await tester.pumpAndSettle();
}

// A new future per use: each test runs in its own fake zone.
Future<ReaperStatus> get running => Future.value(ReaperStatus.running);
Future<ReaperStatus> get notRunning => Future.value(ReaperStatus.notRunning);
Future<ReaperStatus> get unknown => Future.value(ReaperStatus.unknown);

void main() {
  testWidgets('an unknown state shows the dialog and changes nothing', (
    tester,
  ) async {
    final probe = Probe();
    await pumpChange(tester, probe, [unknown]);

    expect(find.text('REAPER is open'), findsOneWidget);
    expect(probe.changes, 0);
    expect(probe.results, isEmpty);
  });

  testWidgets('retry answering unknown keeps the dialog open', (tester) async {
    final probe = Probe();
    await pumpChange(tester, probe, [unknown, unknown]);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('REAPER is open'), findsOneWidget);
    expect(probe.changes, 0);
    expect(probe.results, isEmpty);
  });

  testWidgets('retry answering not running after unknown changes once', (
    tester,
  ) async {
    final probe = Probe();
    await pumpChange(tester, probe, [unknown, notRunning]);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('REAPER is open'), findsNothing);
    expect(probe.changes, 1);
    expect(probe.results, [true]);
  });

  testWidgets('retry after REAPER is gone runs the change once', (
    tester,
  ) async {
    final probe = Probe();
    // Checked before the dialog, then by Retry.
    await pumpChange(tester, probe, [running, notRunning]);
    expect(find.text('REAPER is open'), findsOneWidget);
    expect(find.text('Continue anyway'), findsNothing);
    expect(find.text('REAPER is still running.'), findsNothing);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('REAPER is open'), findsNothing);
    expect(probe.changes, 1);
    expect(probe.results, [true]);
  });

  testWidgets('retry while REAPER runs keeps the dialog open', (tester) async {
    final probe = Probe();
    await pumpChange(tester, probe, [running, running]);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('REAPER is open'), findsOneWidget);
    expect(find.text('REAPER is still running.'), findsOneWidget);
    expect(probe.changes, 0);
    expect(probe.results, isEmpty);
  });

  testWidgets('retry fails then succeeds', (tester) async {
    final probe = Probe();
    await pumpChange(tester, probe, [running, running, notRunning]);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('REAPER is open'), findsOneWidget);
    expect(find.text('REAPER is still running.'), findsOneWidget);
    expect(probe.changes, 0);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('REAPER is open'), findsNothing);
    expect(probe.changes, 1);
    expect(probe.results, [true]);
  });

  testWidgets('retry is disabled while the check runs', (tester) async {
    final probe = Probe();
    final check = Completer<ReaperStatus>();
    await pumpChange(tester, probe, [running, check.future]);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    final retry = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Retry'),
    );
    expect(retry.onPressed, isNull);

    check.complete(ReaperStatus.notRunning);
    await tester.pumpAndSettle();
    expect(find.text('REAPER is open'), findsNothing);
    expect(probe.changes, 1);
    expect(probe.results, [true]);
  });

  testWidgets('cancel does not run the change', (tester) async {
    final probe = Probe();
    await pumpChange(tester, probe, [running]);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('REAPER is open'), findsNothing);
    expect(probe.changes, 0);
    expect(probe.results, [false]);
  });
}
