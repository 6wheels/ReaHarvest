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
/// answers [answers] in order (true: running), then taps it.
Future<void> pumpChange(
  WidgetTester tester,
  Probe probe,
  List<Future<bool>> answers,
) async {
  final queue = [...answers];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        reaperRunningProvider.overrideWithValue(
          () => queue.isEmpty ? Future.value(false) : queue.removeAt(0),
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

void main() {
  testWidgets('retry after REAPER is gone runs the change once', (
    tester,
  ) async {
    final probe = Probe();
    // Checked before the dialog, then by Retry.
    await pumpChange(tester, probe, [Future.value(true), Future.value(false)]);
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
    await pumpChange(tester, probe, [Future.value(true), Future.value(true)]);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('REAPER is open'), findsOneWidget);
    expect(find.text('REAPER is still running.'), findsOneWidget);
    expect(probe.changes, 0);
    expect(probe.results, isEmpty);
  });

  testWidgets('retry fails then succeeds', (tester) async {
    final probe = Probe();
    await pumpChange(tester, probe, [
      Future.value(true),
      Future.value(true),
      Future.value(false),
    ]);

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
    final check = Completer<bool>();
    await pumpChange(tester, probe, [Future.value(true), check.future]);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    final retry = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Retry'),
    );
    expect(retry.onPressed, isNull);

    check.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('REAPER is open'), findsNothing);
    expect(probe.changes, 1);
    expect(probe.results, [true]);
  });

  testWidgets('cancel does not run the change', (tester) async {
    final probe = Probe();
    await pumpChange(tester, probe, [Future.value(true)]);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('REAPER is open'), findsNothing);
    expect(probe.changes, 0);
    expect(probe.results, [false]);
  });
}
