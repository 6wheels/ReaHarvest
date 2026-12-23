import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/common/project_actions.dart';

void main() {
  /// Runs [change] through [runProjectChange]: its result, and the notices.
  Future<(bool, List<String>)> run(
    WidgetTester tester,
    Future<void> Function() change,
  ) async {
    late BuildContext context;
    late WidgetRef ref;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Consumer(
            builder: (c, r, _) {
              (context, ref) = (c, r);
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final done = await runProjectChange(context, ref, change);
    final l10n = AppLocalizations.of(context);
    return (done, [for (final t in ref.read(tasksProvider)) t.label(l10n)]);
  }

  testWidgets('a change done tells nothing', (tester) async {
    final (done, notices) = await run(tester, () async {});
    expect((done, notices.length), (true, 0));
  });

  testWidgets('a cancelled change is no failure', (tester) async {
    final (done, notices) = await run(
      tester,
      () async => throw const TaskCancelled(),
    );
    expect((done, notices.length), (false, 0));
  });

  testWidgets('a failed change is notified', (tester) async {
    final (done, notices) = await run(
      tester,
      () async => throw StateError('locked'),
    );
    expect(done, isFalse);
    expect(notices.single, contains('locked'));
  });
}
