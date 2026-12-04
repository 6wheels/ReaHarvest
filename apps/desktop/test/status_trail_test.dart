import 'package:flutter/gestures.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/shell/status_trail.dart';

void main() {
  Future<void> pump(WidgetTester tester, String? status) => tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.dark),
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 600, child: StatusTrail(status, large: true)),
        ),
      ),
    ),
  );

  /// Horizontal centers of the segments of the trail, left to right.
  List<double> segmentCenters(WidgetTester tester) => [
    for (final e
        in find
            .descendant(
              of: find.byType(StatusTrail),
              matching: find.byType(AnimatedContainer),
            )
            .evaluate())
      tester.getCenter(find.byWidget(e.widget)).dx,
  ];

  double centerOf(WidgetTester tester, String label) =>
      tester.getCenter(find.text(label).last).dx;

  testWidgets('centers each label on its segment, with or without hover', (
    tester,
  ) async {
    await pump(tester, 'recording');
    final centers = segmentCenters(tester);
    expect(centers, hasLength(5));
    // The current label alone, on the third segment.
    expect(centerOf(tester, 'RECORDING'), closeTo(centers[2], 0.5));

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(
      location: tester.getCenter(find.byType(StatusTrail)),
    );
    await tester.pumpAndSettle();
    expect(centerOf(tester, 'RECORDING'), closeTo(centers[2], 0.5));
    expect(centerOf(tester, 'IDEA'), closeTo(centers[0], 0.5));
    expect(centerOf(tester, 'WRITING'), closeTo(centers[1], 0.5));
    expect(centerOf(tester, 'MIXING'), closeTo(centers[3], 0.5));
    expect(centerOf(tester, 'DONE'), closeTo(centers[4], 0.5));
  });

  testWidgets('keeps the current label inside the trail at its ends', (
    tester,
  ) async {
    await pump(tester, 'done');
    final right = tester.getTopRight(find.byType(StatusTrail)).dx;
    expect(
      tester.getTopRight(find.text('DONE').last).dx,
      lessThanOrEqualTo(right),
    );
    await pump(tester, 'idea');
    final left = tester.getTopLeft(find.byType(StatusTrail)).dx;
    expect(
      tester.getTopLeft(find.text('IDEA').last).dx,
      greaterThanOrEqualTo(left),
    );
  });
}
