import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';

/// Behavior of [ConfirmDialog]; its look is in `goldens/`.
void main() {
  late List<String> calls;

  Future<void> pump(
    WidgetTester tester, {
    bool danger = false,
    bool busy = false,
  }) {
    calls = [];
    return tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: ConfirmDialog(
          title: 'Delete it?',
          content: 'This cannot be undone.',
          action: 'Delete',
          cancel: 'Keep',
          danger: danger,
          busy: busy,
          onConfirm: () => calls.add('confirm'),
          onCancel: () => calls.add('cancel'),
        ),
      ),
    );
  }

  final confirm = find.byType(FilledButton);
  final cancel = find.byType(TextButton);

  Color background(WidgetTester tester) => tester
      .widget<Material>(
        find.descendant(of: confirm, matching: find.byType(Material)).first,
      )
      .color!;

  testWidgets('tells which button was clicked', (tester) async {
    await pump(tester);
    expect(find.text('Delete it?'), findsOne);
    expect(find.text('This cannot be undone.'), findsOne);
    await tester.tap(cancel);
    await tester.tap(confirm);
    expect(calls, ['cancel', 'confirm']);
  });

  testWidgets('is answered with the keyboard', (tester) async {
    await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(calls, ['cancel', 'confirm']);
  });

  testWidgets('exposes its buttons to the semantics', (tester) async {
    await pump(tester);
    for (final (button, label) in [(cancel, 'Keep'), (confirm, 'Delete')]) {
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: label,
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
    }
  });

  testWidgets('shows the progress and does nothing while busy', (tester) async {
    await pump(tester);
    final size = tester.getSize(confirm);
    await pump(tester, busy: true);
    expect(tester.widget<BusyLabel>(find.byType(BusyLabel)).busy, isTrue);
    expect(tester.getSize(confirm), size);
    await tester.tap(cancel);
    await tester.tap(confirm);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(calls, isEmpty);
  });

  testWidgets('has the danger style only when asked', (tester) async {
    final error = buildTheme(Brightness.dark).colorScheme.error;
    await pump(tester, danger: true);
    expect(background(tester), error);
    await pump(tester);
    await tester.pumpAndSettle();
    expect(background(tester), isNot(error));
  });
}
