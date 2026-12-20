import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/library_setup/known_values_editor.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';

void main() {
  Future<void> pump(WidgetTester tester, List<List<KnownValue>> changes) =>
      tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: KnownValuesEditor(
              layout: Layout.classic(),
              values: const [],
              onChanged: changes.add,
            ),
          ),
        ),
      );

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
  }

  testWidgets('refuses a reserved folder name, in any case', (tester) async {
    final changes = <List<KnownValue>>[];
    await pump(tester, changes);
    for (final name in ['Versions', 'versions', 'ASSETS', 'Media']) {
      await type(tester, name);
      expect(find.text('Name reserved by the application'), findsOne);
      expect(find.text('Invalid level name'), findsNothing);
      expect(find.byType(IconAction), findsNothing);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }
    expect(changes, isEmpty);
  });

  testWidgets('keeps the invalid name message for an invalid name', (
    tester,
  ) async {
    await pump(tester, []);
    await type(tester, 'a/b');
    expect(find.text('Invalid level name'), findsOne);
    expect(find.text('Name reserved by the application'), findsNothing);
    expect(find.byType(IconAction), findsNothing);
  });

  testWidgets('accepts Unsorted and an ordinary name', (tester) async {
    final changes = <List<KnownValue>>[];
    await pump(tester, changes);
    for (final name in ['Unsorted', 'Rock']) {
      await type(tester, name);
      expect(find.text('Name reserved by the application'), findsNothing);
      expect(find.text('Invalid level name'), findsNothing);
      expect(find.byType(IconAction), findsOne);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }
    expect(changes, hasLength(2));
  });
}
