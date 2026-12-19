import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/to_sort/version_fields.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

/// Keyboard focus of the kit `Dropdown`, and the tab order of the version
/// fields of a fix.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.dark),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: Center(child: child)),
    ),
  );

  /// Whether the focused node sits inside the widget found by [finder].
  bool focusIn(Finder finder) {
    final target = finder.evaluate().single;
    final context = FocusManager.instance.primaryFocus?.context;
    if (context == null) return false;
    if (context == target) return true;
    var found = false;
    context.visitAncestorElements((e) {
      found = e == target;
      return !found;
    });
    return found;
  }

  Future<void> tab(WidgetTester tester, {bool shift = false}) async {
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pumpAndSettle();
  }

  Widget dropdown(
    Key k, {
    bool enabled = true,
    ValueChanged<String>? onChanged,
  }) => SizedBox(
    width: 200,
    child: Dropdown<String>(
      key: k,
      enabled: enabled,
      value: 'b',
      options: const {'a': 'Artist', 'b': 'Album', 'c': 'Title'},
      onChanged: onChanged ?? (_) {},
    ),
  );

  const first = Key('first');
  const second = Key('second');

  group('Dropdown focus', () {
    testWidgets('Tab and Shift+Tab go through the fields in order', (
      tester,
    ) async {
      await pump(
        tester,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            dropdown(first),
            const SizedBox(width: 200, child: TextField(key: Key('text'))),
            dropdown(second),
          ],
        ),
      );
      await tab(tester);
      expect(focusIn(find.byKey(first)), isTrue);
      await tab(tester);
      expect(focusIn(find.byKey(const Key('text'))), isTrue);
      await tab(tester);
      expect(focusIn(find.byKey(second)), isTrue);
      await tab(tester, shift: true);
      expect(focusIn(find.byKey(const Key('text'))), isTrue);
    });

    testWidgets('autofocus takes the focus at once', (tester) async {
      await pump(
        tester,
        SizedBox(
          width: 200,
          child: Dropdown<String>(
            autofocus: true,
            value: 'a',
            options: const {'a': 'Artist'},
            onChanged: (_) {},
          ),
        ),
      );
      expect(focusIn(find.byType(Dropdown<String>)), isTrue);
    });

    for (final (name, press) in <(String, Future<void> Function(WidgetTester))>[
      ('Enter', (t) => key(t, LogicalKeyboardKey.enter)),
      ('Space', (t) => key(t, LogicalKeyboardKey.space)),
      (
        'Alt+Down',
        (t) async {
          await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
          await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
          await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await t.pumpAndSettle();
        },
      ),
    ]) {
      testWidgets('$name opens it on the current option', (tester) async {
        await pump(tester, dropdown(first));
        await tab(tester);
        expect(find.text('Title'), findsNothing);
        await press(tester);
        expect(find.text('Title'), findsOne);
        expect(focusIn(find.widgetWithText(MenuItemButton, 'Album')), isTrue);
      });
    }

    testWidgets('arrows and Enter choose an option', (tester) async {
      final chosen = <String>[];
      await pump(tester, dropdown(first, onChanged: chosen.add));
      await tab(tester);
      await key(tester, LogicalKeyboardKey.enter);
      await key(tester, LogicalKeyboardKey.arrowDown);
      await key(tester, LogicalKeyboardKey.enter);
      expect(chosen, ['c']);
      // The menu is closed and the field has the focus again.
      expect(find.text('Artist'), findsNothing);
      expect(focusIn(find.byKey(first)), isTrue);
    });

    testWidgets('Escape closes the menu and gives the focus back', (
      tester,
    ) async {
      final chosen = <String>[];
      await pump(tester, dropdown(first, onChanged: chosen.add));
      await tab(tester);
      await key(tester, LogicalKeyboardKey.enter);
      expect(find.text('Artist'), findsOne);
      await key(tester, LogicalKeyboardKey.escape);
      expect(find.text('Artist'), findsNothing);
      expect(chosen, isEmpty);
      expect(focusIn(find.byKey(first)), isTrue);
    });

    testWidgets('a disabled one stays out of the traversal', (tester) async {
      await pump(
        tester,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [dropdown(first, enabled: false), dropdown(second)],
        ),
      );
      await tab(tester);
      expect(focusIn(find.byKey(first)), isFalse);
      expect(focusIn(find.byKey(second)), isTrue);
    });
  });

  testWidgets('the version fields are tabbed Label, Folder, Owner, Status, '
      'then the next version', (tester) async {
    FixVersion version(String path) =>
        FixVersion(path, folder: 'Assets', label: 'Take', status: 'recording');
    const next = Key('next');
    await pump(
      tester,
      SizedBox(
        width: 700,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, k) in const [Key('v1'), next].indexed)
              VersionFields(
                key: k,
                project: 'take$i/take.rpp',
                version: version('A/B/C/take$i/take.rpp'),
                members: const [Member(MemberId('m1'), 'Sam')],
                statuses: const {'recording': 'Recording', 'mixing': 'Mixing'},
                onChanged: (_) {},
              ),
          ],
        ),
      ),
    );
    final v1 = find.byKey(const Key('v1'));
    final fields = find.descendant(of: v1, matching: find.byType(TextField));
    final drops = find.descendant(
      of: v1,
      matching: find.byWidgetPredicate((w) => w is Dropdown),
    );
    final switches = find.descendant(
      of: v1,
      matching: find.byType(LightSwitch),
    );
    await tab(tester);
    expect(focusIn(fields.at(0)), isTrue, reason: 'label');
    await tab(tester);
    expect(focusIn(drops.at(0)), isTrue, reason: 'owner');
    await tab(tester);
    expect(focusIn(drops.at(1)), isTrue, reason: 'status');
    await tab(tester);
    expect(focusIn(switches), isTrue, reason: 'folder switch');
    // The folder differs from the label: editable.
    await tab(tester);
    expect(focusIn(fields.at(1)), isTrue, reason: 'folder');
    await tab(tester);
    expect(focusIn(find.byKey(next)), isTrue, reason: 'next version');
  });

  testWidgets('a folder following its label is skipped by the tab', (
    tester,
  ) async {
    const next = Key('next');
    await pump(
      tester,
      SizedBox(
        width: 700,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            VersionFields(
              key: const Key('v1'),
              project: 'take.rpp',
              version: const FixVersion(
                'A/take.rpp',
                folder: 'Take',
                label: 'Take',
              ),
              onChanged: (_) {},
            ),
            VersionFields(
              key: next,
              project: 'take2.rpp',
              version: const FixVersion(
                'A/take2.rpp',
                folder: 'Take',
                label: 'Take',
              ),
              onChanged: (_) {},
            ),
          ],
        ),
      ),
    );
    final v1 = find.byKey(const Key('v1'));
    await tab(tester);
    expect(
      focusIn(find.descendant(of: v1, matching: find.byType(TextField)).first),
      isTrue,
      reason: 'label',
    );
    await tab(tester);
    expect(
      focusIn(find.descendant(of: v1, matching: find.byType(LightSwitch))),
      isTrue,
      reason: 'switch',
    );
    await tab(tester);
    expect(focusIn(find.byKey(next)), isTrue, reason: 'next version');
  });
}
