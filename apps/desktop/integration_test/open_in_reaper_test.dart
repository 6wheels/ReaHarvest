import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/ui/library/overview.dart';
import 'package:reaharvest/ui/library/title_card.dart';
import 'package:reaharvest/ui/title_detail/title_detail_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'harness.dart';

/// Opening in REAPER from the card, the overview and the detail, and the
/// warning before a project is changed while REAPER runs (SPEC §5.7, #15,
/// #59): `flutter test integration_test/open_in_reaper_test.dart -d
/// windows`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUp(() => h = Harness());

  tearDown(() => h.dispose());

  testWidgets('opens versions in REAPER and waits for it to close', (
    tester,
  ) async {
    final older = h.copyCleanProject(
      'Band/Artist/Album/Song/Versions/v1/v1.rpp',
    );
    final latest = h.copyCleanProject(
      'Band/Artist/Album/Song/Versions/v2/v2.rpp',
    );
    File(older).setLastModifiedSync(DateTime(2026, 1, 1));
    File(latest).setLastModifiedSync(DateTime(2026, 2, 1));
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(tester, 'Band', Layout.classic());
    final reaper = h.detectedReaper!;

    // Quick action of the selected card: the latest version.
    final card = find.widgetWithText(TitleCard, 'Song');
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: card, matching: find.byTooltip('Open in REAPER')),
    );
    await waitFor(tester, () => h.launched.length == 1, reason: 'card');
    expect(h.launched.last, (reaper, latest));

    // "…" menu of the card (#60): the folder of the title in the file
    // explorer, the new version dialog, a backup point of the version that
    // "Open in REAPER" picks.
    final more = find.descendant(
      of: card,
      matching: find.byTooltip('More actions'),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show in file explorer'));
    await tester.pumpAndSettle();
    expect(h.openedFolders, [h.path('Band/Artist/Album/Song')]);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New version'));
    await tester.pumpAndSettle();
    expect(dialogField('Label'), findsOne);
    await tapText(tester, 'Cancel');
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a backup point'));
    await waitForText(tester, 'Backup point created');
    expect(
      Directory(p.join(p.dirname(latest), '.history')).listSync(),
      hasLength(1),
    );

    // Recent versions of the overview, the latest first.
    final recent = find.descendant(
      of: find.byType(Overview),
      matching: find.byTooltip('Open in REAPER'),
    );
    expect(recent, findsNWidgets(2));
    await tester.tap(recent.last);
    await waitFor(tester, () => h.launched.length == 2, reason: 'overview');
    expect(h.launched.last, (reaper, older));

    // Selected version of the detail.
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TitleDetailPage), findsOne);

    // Assets tab (#106): a short text without the folder, then a button
    // opening it in the file explorer.
    final assets = h.path('Band/Artist/Album/Song/Assets');
    await tapText(tester, 'ASSETS');
    await waitForText(tester, 'No assets yet.');
    expect(find.text('Open the Assets folder'), findsNothing);
    Directory(assets).createSync();
    await tapText(tester, 'VERSIONS');
    await tapText(tester, 'ASSETS');
    await waitForText(tester, 'Open the Assets folder');
    h.openedFolders.clear();
    await tapText(tester, 'Open the Assets folder');
    expect(h.openedFolders, [assets]);
    await tapText(tester, 'VERSIONS');

    final open = find.widgetWithText(FilledButton, 'Open in REAPER');
    await tester.tap(open);
    await waitFor(tester, () => h.launched.length == 3, reason: 'detail');
    expect(h.launched.last, (reaper, latest));

    // REAPER not found: nothing is launched, the user is told.
    h.detectedReaper = null;
    h.container.invalidate(detectedReaperProvider);
    await tester.tap(open);
    await waitForText(
      tester,
      'REAPER was not found. Set its location in the settings.',
    );
    expect(h.launched, hasLength(3));

    // A project change waits while REAPER runs: cancelled, the file is
    // left as it was.
    final before = File(latest).readAsStringSync();
    h.reaperRunning = true;
    await tester.enterText(find.widgetWithText(TextField, 'Label'), 'final');
    await tester.pumpAndSettle();
    final adopt = find.widgetWithText(FilledButton, 'Adopt');
    await tester.tap(adopt);
    await waitForText(tester, 'REAPER is open');
    // Retry with REAPER still running: the warning stays, and says so (#88).
    expect(find.text('REAPER is still running.'), findsNothing);
    await tapText(tester, 'Retry');
    expect(find.text('REAPER is open'), findsOne);
    expect(find.text('REAPER is still running.'), findsOne);
    expect(File(latest).readAsStringSync(), before);
    await tapText(tester, 'Cancel');
    expect(find.text('REAPER is open'), findsNothing);
    expect(File(latest).readAsStringSync(), before);
    expect(adopt, findsOne);

    // Retry once REAPER is closed: the warning closes and the change runs.
    await tester.tap(adopt);
    await waitForText(tester, 'REAPER is open');
    h.reaperRunning = false;
    await tapText(tester, 'Retry');
    await waitFor(tester, () => adopt.evaluate().isEmpty, reason: 'adopted');
    expect(find.text('REAPER is open'), findsNothing);
    expect(File(latest).readAsStringSync(), contains('VERSIONID'));
  });
}
