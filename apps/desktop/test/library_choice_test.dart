import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/library_setup/library_choice.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    LibraryChoiceKind? value,
    List<LibraryChoiceKind> changes,
  ) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.dark),
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: LibraryChoice(value: value, onChanged: changes.add),
      ),
    ),
  );

  Iterable<ChoiceRow> rows(WidgetTester tester) =>
      tester.widgetList<ChoiceRow>(find.byType(ChoiceRow));

  testWidgets('shows three choices, none checked, Join disabled', (
    tester,
  ) async {
    final changes = <LibraryChoiceKind>[];
    await pump(tester, null, changes);
    expect(rows(tester).map((r) => r.selected), [false, false, false]);
    expect(rows(tester).map((r) => r.onTap == null), [true, false, false]);
    expect(find.text("Join my band's library"), findsOneWidget);
    expect(find.textContaining('Coming soon'), findsOneWidget);

    await tester.tap(find.text("Join my band's library"));
    await tester.tap(find.text('Organize a collaboration folder'));
    await tester.tap(find.text('Create a new library'));
    expect(changes, [LibraryChoiceKind.organize, LibraryChoiceKind.create]);
  });

  testWidgets('checks only the given choice', (tester) async {
    await pump(tester, LibraryChoiceKind.create, []);
    expect(rows(tester).map((r) => r.selected), [false, false, true]);
  });

  test('every text of the choices is translated', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final fr = lookupAppLocalizations(const Locale('fr'));
    for (final (a, b) in [
      (en.joinLibrary, fr.joinLibrary),
      (en.joinLibraryHint, fr.joinLibraryHint),
      (en.organizeFolderHint, fr.organizeFolderHint),
      (en.createLibraryChoice, fr.createLibraryChoice),
      (en.createLibraryChoiceHint, fr.createLibraryChoiceHint),
    ]) {
      expect(b, isNot(a));
    }
    expect(fr.joinLibrary, 'Rejoindre la bibliothèque de mon groupe');
  });
}
