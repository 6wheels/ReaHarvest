import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import 'l10n/app_localizations.dart';
import 'state/providers.dart';
import 'theme/app_theme.dart';
import 'ui/library_setup/first_run_wizard.dart';
import 'ui/dialogs/interrupted_fix_dialog.dart';
import 'ui/library/library_page.dart';
import 'ui/shell/foreground_task_host.dart';
import 'ui/shell/foreground_lock.dart';
import 'ui/shell/foreground_wait.dart';
import 'ui/shell/tasks_zone.dart';

class ReaHarvestApp extends ConsumerWidget {
  const ReaHarvestApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only what the app shell needs: navigation changes are saved in the
    // settings too, and must not rebuild the whole application.
    final (theme, accentPreference, language, textScale) = ref.watch(
      settingsProvider.select(
        (s) => (s.theme, s.accent, s.language, s.textScale),
      ),
    );
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light, accent: accentPreference),
      darkTheme: buildTheme(Brightness.dark, accent: accentPreference),
      themeMode: switch (theme) {
        ThemePreference.system => ThemeMode.system,
        ThemePreference.light => ThemeMode.light,
        ThemePreference.dark => ThemeMode.dark,
      },
      themeAnimationDuration: Motion.medium,
      // System language when null; English when it is not supported (first
      // supported locale).
      locale: language == AppSettings.systemLanguage ? null : Locale(language),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        // The tasks zone stays at the bottom, below every page.
        child: Column(
          children: [
            Expanded(child: ForegroundWait(child: child!)),
            const ForegroundLock(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [TasksZone(), InterruptedFixPrompt()],
              ),
            ),
            const ForegroundTaskHost(),
          ],
        ),
      ),
      home: AnimatedSwitcher(
        duration: Motion.slow,
        child: ref.watch(wizardActiveProvider)
            ? const FirstRunWizard()
            : const LibraryPage(),
      ),
    );
  }
}
