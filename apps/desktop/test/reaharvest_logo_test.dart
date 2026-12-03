import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';

void main() {
  testWidgets('the logo draws the bundled PNG at the given size', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: const Scaffold(body: ReaHarvestLogo(size: IconSize.m)),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image as AssetImage;
    expect(provider.assetName, 'assets/brand/reaharvest-1024.png');
    expect(tester.getSize(find.byType(Image)), const Size.square(IconSize.m));
  });

  testWidgets('the logo is announced as ReaHarvest', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: const Scaffold(body: ReaHarvestLogo()),
      ),
    );

    expect(find.bySemanticsLabel('ReaHarvest'), findsOneWidget);
  });
}
