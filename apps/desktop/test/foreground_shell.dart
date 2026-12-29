import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/dialogs/interrupted_fix_dialog.dart';
import 'package:reaharvest/ui/shell/foreground_lock.dart';
import 'package:reaharvest/ui/shell/foreground_task_host.dart';
import 'package:reaharvest/ui/shell/foreground_wait.dart';
import 'package:reaharvest/ui/shell/tasks_zone.dart';

/// Shows [home] in the shell of the application: the navigator that waits
/// for the popup, [zone] behind its lock, and the host of the popup.
Future<void> pumpShell(
  WidgetTester tester,
  ProviderContainer container,
  Widget home, {
  Widget zone = const TasksZone(),
}) => tester.pumpWidget(
  UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      navigatorKey: appNavigatorKey,
      theme: buildTheme(Brightness.dark),
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => Column(
        children: [
          Expanded(child: ForegroundWait(child: child!)),
          ForegroundLock(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [zone, const InterruptedFixPrompt()],
            ),
          ),
          const ForegroundTaskHost(),
        ],
      ),
      home: Scaffold(body: home),
    ),
  ),
);

/// Runs a foreground task, as the version actions do, until [until] ends.
Future<void> holdTask(
  ProviderContainer container,
  Future<void> until, {
  bool cancellable = false,
}) => container
    .read(tasksProvider.notifier)
    .run(
      (_) => 'Held',
      (_) => until,
      foreground: true,
      quiet: true,
      cancellable: cancellable,
    );

/// Lets a transition end: a breathing light never settles. Stays far below
/// the delay of the popup.
Future<void> transition(WidgetTester tester) async {
  for (var i = 0; i < 9; i++) {
    await tester.pump(const Duration(milliseconds: 40));
  }
}
