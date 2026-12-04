import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/settings/about_page.dart';

Future<void> _pumpAbout(WidgetTester tester, Locale locale) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildTheme(Brightness.light),
      locale: locale,
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: const Scaffold(body: AboutPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the About page shows the REAPER attribution in English', (
    tester,
  ) async {
    await _pumpAbout(tester, const Locale('en'));

    expect(
      find.text(
        'REAPER is a registered trademark of Cockos Incorporated, '
        'used with permission.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'ReaHarvest is an independent project, not affiliated with or '
        'endorsed by Cockos Incorporated.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the About page shows the REAPER attribution in French', (
    tester,
  ) async {
    await _pumpAbout(tester, const Locale('fr'));

    expect(
      find.text(
        'REAPER est une marque déposée de Cockos Incorporated, '
        'utilisée avec autorisation.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'ReaHarvest est un projet indépendant, ni affilié à Cockos '
        'Incorporated ni approuvé par elle.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the About page shows the ReaHarvest logo', (tester) async {
    await _pumpAbout(tester, const Locale('en'));

    expect(find.byType(ReaHarvestLogo), findsOneWidget);
  });

  testWidgets('the REAPER logo notice is declared as a bundle asset', (
    tester,
  ) async {
    // The licenses entry of main.dart loads this file from the bundle.
    final notice = await rootBundle.loadString(
      'assets/third_party/reaper/NOTICE',
    );
    expect(notice, contains('REAPER is a registered trademark'));
  });
}
