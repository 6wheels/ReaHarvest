import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest_library/reaharvest_library.dart'
    show AccentPreference;

/// The theme animations of the buttons (an `AnimatedTheme` in each), the
/// app's left out.
Iterable<ImplicitlyAnimatedWidgetState> _buttonThemes(WidgetTester tester) =>
    find
        .descendant(
          of: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          matching: find.byType(AnimatedTheme),
        )
        .evaluate()
        .map((e) => (e as StatefulElement).state)
        .whereType<ImplicitlyAnimatedWidgetState>();

/// How many button theme animations are running.
int _running(WidgetTester tester) => _buttonThemes(
  tester,
  // ignore: invalid_use_of_protected_member
).where((s) => s.controller.isAnimating).length;

void main() {
  late StateSetter rebuild;
  var mode = ThemeMode.dark;
  var accent = AccentPreference.neutral;

  // One button of each kind of the theme, and the kit's action.
  Future<void> pumpButtons(WidgetTester tester) {
    mode = ThemeMode.dark;
    accent = AccentPreference.neutral;
    return tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return MaterialApp(
            theme: buildTheme(Brightness.light, accent: accent),
            darkTheme: buildTheme(Brightness.dark, accent: accent),
            themeMode: mode,
            themeAnimationDuration: Motion.medium,
            home: Scaffold(
              body: Column(
                children: [
                  IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
                  FilledButton(onPressed: () {}, child: const Text('Filled')),
                  OutlinedButton(onPressed: () {}, child: const Text('Out')),
                  TextButton(onPressed: () {}, child: const Text('Text')),
                  IconAction(
                    icon: const Icon(Icons.add),
                    tooltip: 'Action',
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  testWidgets('a button rebuilt with an unchanged theme starts no animation', (
    tester,
  ) async {
    await pumpButtons(tester);
    await tester.pumpAndSettle();
    expect(_buttonThemes(tester), hasLength(5));
    rebuild(() {});
    await tester.pump();
    expect(_running(tester), 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('the buttons follow a theme change without their own animation, '
      'and 20 changes leave none running', (tester) async {
    await pumpButtons(tester);
    await tester.pumpAndSettle();
    for (var n = 1; n <= 20; n++) {
      rebuild(() {
        if (n.isOdd) {
          mode = mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
        } else {
          accent = AccentPreference
              .values[(accent.index + 1) % AccentPreference.values.length];
        }
      });
      // Each frame of the app's theme animation hands the buttons a new
      // interpolated theme: none of them may start an animation of its own
      // from it (a lerp nested in the previous one).
      for (var frame = 0; frame < 30; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(_running(tester), 0, reason: 'change $n, frame $frame');
      }
    }
    await tester.pumpAndSettle();
    expect(_running(tester), 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
