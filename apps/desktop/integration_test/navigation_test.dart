import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/state/library_scans.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/common/labels.dart';
import 'package:reaharvest/ui/library/overview.dart';
import 'package:reaharvest/ui/library/title_card.dart';
import 'package:reaharvest/ui/title_detail/title_detail_page.dart';
import 'package:reaharvest/ui/library/title_tree.dart';
import 'package:reaharvest/ui/library/title_list.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import 'harness.dart';

/// Search, filters, display modes and saved views kept after a restart;
/// overview dock and back navigation from the title detail (SPEC §5.2,
/// #59): `flutter test integration_test/navigation_test.dart -d windows`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUp(() => h = Harness());

  tearDown(() => h.dispose());

  Finder search() =>
      find.widgetWithText(TextField, 'Search titles, tags, versions…');
  Finder chip(String label) => find.widgetWithText(
    Pill,
    label.toUpperCase().replaceAll(': ', labelSeparator),
  );

  /// Names of the title cards shown.
  Set<String> cards(WidgetTester tester) => {
    for (final c in tester.widgetList<TitleCard>(find.byType(TitleCard)))
      titleName(c.title),
  };

  Future<void> showsCards(WidgetTester tester, Set<String> names) => waitFor(
    tester,
    () =>
        cards(tester).length == names.length &&
        cards(tester).containsAll(names),
    reason: '$names',
  );

  testWidgets('the titles stay shown during a scan', (tester) async {
    for (final title in [
      'Artist/Album/Song',
      'Artist/Album/Ballad',
      'Other/Live/Encore',
    ]) {
      h.copyCleanProject('Band/$title/Versions/v1/v1.rpp');
    }
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(tester, 'Band', Layout.classic());
    await showsCards(tester, {'Song', 'Ballad', 'Encore'});

    // A scan runs (counted as the scans do) while the titles are shown.
    final done = Completer<void>();
    final running = h.container
        .read(scanActiveProvider.notifier)
        .counted(() => done.future);
    await tester.pumpAndSettle();
    expect(h.container.read(scanActiveProvider), 1);
    expect(find.text('Scanning the libraries…'), findsNothing);
    await showsCards(tester, {'Song', 'Ballad', 'Encore'});

    done.complete();
    await running;
    await tester.pumpAndSettle();
    await showsCards(tester, {'Song', 'Ballad', 'Encore'});
  });

  testWidgets('keeps search, filters, views and modes after a restart', (
    tester,
  ) async {
    for (final title in [
      'Artist/Album/Song',
      'Artist/Album/Ballad',
      'Other/Live/Encore',
    ]) {
      h.copyCleanProject('Band/$title/Versions/v1/v1.rpp');
    }
    // A free tag on Song, read from its node file.
    File(h.path('Band/Artist/Album/Song/.node.json')).writeAsStringSync(
      '{"nodeId":"01J00000000000000000000000","level":"title",'
      '"tags":["standard C"]}',
    );
    // A second tag on Ballad: the Tags filter is offered with two values.
    File(h.path('Band/Artist/Album/Ballad/.node.json')).writeAsStringSync(
      '{"nodeId":"01J00000000000000000000001","level":"title",'
      '"tags":["live"]}',
    );
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(tester, 'Band', Layout.classic());
    await showsCards(tester, {'Song', 'Ballad', 'Encore'});

    // Search.
    await tester.enterText(search(), 'ballad');
    await showsCards(tester, {'Ballad'});
    await tester.enterText(search(), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No title matches “zzz”'), findsOne);
    await tester.enterText(search(), '');
    await showsCards(tester, {'Song', 'Ballad', 'Encore'});

    // Tag filter, saved as a view.
    await tester.tap(chip('Artist'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Other'));
    await tester.pumpAndSettle();
    await tester.tap(chip('Artist: Other'));
    await tester.pumpAndSettle();
    await showsCards(tester, {'Encore'});
    await tester.tap(chip('Views'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Save current view…');
    await tester.enterText(dialogField('View name'), 'Live');
    await tapText(tester, 'Save current view');
    await tapText(tester, 'CLEAR FILTERS');
    await showsCards(tester, {'Song', 'Ballad', 'Encore'});

    // Tags filter: a title matches one of the chosen tags.
    await tester.tap(chip('Tags'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'standard C'));
    await tester.pumpAndSettle();
    await tester.tap(chip('Tags: standard C'));
    await tester.pumpAndSettle();
    await showsCards(tester, {'Song'});
    await tapText(tester, 'CLEAR FILTERS');
    await showsCards(tester, {'Song', 'Ballad', 'Encore'});

    // List: a click on a row opens the overview.
    await tapTooltip(tester, 'List');
    expect(find.byType(TitleList), findsOne);
    // One column per level above the title.
    expect(
      [
        for (final w in tester.widgetList<Text>(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w.runtimeType.toString() == '_HeaderCell',
            ),
            matching: find.byType(Text),
          ),
        ))
          w.data,
      ],
      [
        'TITLE',
        'ARTIST',
        'ALBUM',
        'VERSIONS',
        'BPM',
        'STATUS',
        'TAGS',
        'MODIFIED',
      ],
    );
    await tapText(tester, 'Song');
    expect(find.byType(Overview), findsOne);
    // The tag is shown once in the overview, read only.
    final tag = find.descendant(
      of: find.byType(Overview),
      matching: find.widgetWithText(Pill, 'standard C'),
    );
    await waitFor(
      tester,
      () => tag.evaluate().isNotEmpty,
      reason: 'tag in the overview',
    );
    expect(tag, findsOne);
    expect(tester.widget<Pill>(tag).onDeleted, isNull);
    expect(find.text('RECENT VERSIONS'), findsOne);

    // Tree: every level shows the count of what it holds.
    await tapTooltip(tester, 'Tree');
    expect(find.byType(TitleTree), findsOne);
    expect(find.text('1 album'), findsNWidgets(2));
    expect(find.text('2 titles'), findsOne);
    await tapTooltip(tester, 'List');
    expect(find.byType(TitleList), findsOne);

    // Title detail, and back with Escape, the back button or the mouse.
    Future<void> openDetail() async {
      await tester.tap(
        find.descendant(
          of: find.byType(Overview),
          matching: find.byTooltip('Open detail'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TitleDetailPage), findsOne);
    }

    Future<void> isBack() async {
      await tester.pumpAndSettle();
      expect(find.byType(TitleDetailPage), findsNothing);
      expect(find.byType(TitleList), findsOne);
      expect(find.byType(Overview), findsOne);
    }

    await openDetail();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await isBack();
    await openDetail();
    await tapTooltip(tester, 'Back');
    await isBack();
    await openDetail();
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kBackMouseButton,
    );
    await mouse.down(tester.getCenter(find.byType(TitleDetailPage)));
    await mouse.up();
    await isBack();
    // Enter in the search bar opens the detail of the overview title.
    const hint = 'Enter: open the detail · Ctrl+Enter: open in REAPER';
    await tester.enterText(search(), 'son');
    await tester.pumpAndSettle();
    // The shortcuts are written under the field with one result only.
    expect(find.text(hint), findsOne);
    await tester.enterText(search(), '');
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);
    await tester.enterText(search(), 'son');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(TitleDetailPage), findsOne);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await isBack();
    expect(find.widgetWithText(TextField, 'son'), findsOne);
    // The query is saved once typing pauses.
    await waitFor(
      tester,
      () => h.settings.navigation.query == 'son',
      reason: 'query saved',
    );

    // Everything is back after a restart.
    await h.restart(tester);
    expect(find.widgetWithText(TextField, 'son'), findsOne);
    expect(find.byType(TitleList), findsOne);
    expect(find.text('Song'), findsOne);
    expect(find.text('Ballad'), findsNothing);
    final navigation = h.settings.navigation;
    expect(navigation.displayMode, DisplayMode.list);
    await tester.tap(chip('Views'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Live');
    await tester.pumpAndSettle();
    expect(find.text('Encore'), findsOne);
    expect(find.text('Song'), findsNothing);
    expect(chip('Artist: Other'), findsOne);
    expect(find.widgetWithText(TextField, 'son'), findsNothing);
    await tapTooltip(tester, 'Cards');
    await showsCards(tester, {'Encore'});
  });
}
