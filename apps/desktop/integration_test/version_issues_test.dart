import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reaharvest/ui/library/overview.dart';
import 'package:reaharvest/ui/library/title_card.dart';
import 'package:reaharvest/ui/title_detail/title_detail_page.dart';
import 'package:reaharvest/ui/to_sort/to_sort_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_rpp/reaharvest_rpp.dart';

import 'harness.dart';

/// Issues of a version and of a title in the title detail (#84): the media
/// of a version brought into its `Media/`, its render target set to
/// `Renders`, and the link to "To sort": `flutter test
/// integration_test/version_issues_test.dart -d windows`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUp(() => h = Harness());

  tearDown(() => h.dispose());

  const song = 'Band/Artist/Album/Song';

  String project() =>
      File(h.path('$song/Versions/v1/v1.rpp')).readAsStringSync();

  Future<void> tapText(WidgetTester tester, String text) async {
    // The version pane scrolls: the action may be below the window.
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('fixes the media and the render target of a version', (
    tester,
  ) async {
    // An adopted version whose media lie outside its folder, with its
    // record path and render target elsewhere, and a project beside it.
    final text = [
      '<REAPER_PROJECT 0.1 "7.0" 0',
      '  RECORD_PATH "audio-files" ""',
      '  RENDER_FILE "D:/Export"',
      '  <TRACK',
      '    <ITEM',
      '      <SOURCE WAVE',
      '        FILE "../../wave/kick.wav"',
      '      >',
      '    >',
      '  >',
      '>',
      '',
    ].join('\n');
    final date = DateTime(2024, 3, 4, 5, 6, 7);
    File(h.path('$song/Versions/v1/v1.rpp'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        setExtState(
          text,
          VersionMetadata.section,
          VersionMetadata(id: VersionId.generate()).toExtState(),
        ),
      )
      ..setLastModifiedSync(date);
    File(h.path('$song/wave/kick.wav'))
      ..createSync(recursive: true)
      ..writeAsStringSync('kick');
    h.copyFixture('render.rpp', '$song/loose.rpp');
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    await h.addLibrary(
      tester,
      'Band',
      Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
    );

    await tester.tap(find.widgetWithText(TitleCard, 'Song'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TitleDetailPage), findsOne);

    // What is wrong with the version, and with the title.
    expect(find.text('ISSUES'), findsOne);
    for (final line in [
      'Media outside the version folder',
      'Record path other than Media',
      'Render target outside Renders',
    ]) {
      expect(find.text(line), findsOne, reason: line);
    }
    // The media listed, here and in the details of the version.
    expect(find.text('../../wave/kick.wav'), findsWidgets);
    expect(find.text('Projects outside a version folder'), findsOne);

    // The render target first (the media fix would set it too, #263):
    // only its line changes, the date is kept.
    final other = project().replaceAll('RENDER_FILE "D:/Export"', '');
    await tapText(tester, 'Render into Renders');
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Render into Renders'),
      ),
    );
    await waitFor(
      tester,
      () => find.text('Render into Renders').evaluate().isEmpty,
      reason: 'render target set',
    );
    expect(project(), contains('RENDER_FILE Renders'));
    expect(project().replaceAll('RENDER_FILE Renders', ''), other);
    expect(File(h.path('$song/Versions/v1/v1.rpp')).lastModifiedSync(), date);

    // The media of the version: previewed, then brought into its Media.
    await tapText(tester, 'Organize the media of this version…');
    final confirm = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(
        FilledButton,
        'Organize the media of this version',
      ),
    );
    // The plan is computed in an isolate: the button waits for it.
    await waitFor(
      tester,
      () =>
          confirm.evaluate().isNotEmpty &&
          tester.widget<FilledButton>(confirm).onPressed != null,
      reason: 'preview of the media',
    );
    final before = h.tasks.length;
    await tester.tap(confirm);
    await waitFor(
      tester,
      () => h.tasks.length > before && !h.tasks[before].isRunning,
      reason: 'media organized',
    );
    await tapText(tester, 'Close');
    expect(
      File(h.path('$song/Versions/v1/Media/kick.wav')).existsSync(),
      isTrue,
    );
    expect(File(h.path('$song/wave/kick.wav')).existsSync(), isFalse);
    expect(project(), contains('RECORD_PATH Media'));
    expect(project(), contains('RENDER_FILE Renders'));
    await waitFor(
      tester,
      () => find.text('Media outside the version folder').evaluate().isEmpty,
      reason: 'media issues gone',
    );
    expect(find.text('Organize the media of this version…'), findsNothing);

    expect(find.text('ISSUES'), findsNothing);

    // The issue of the title itself: opens its card in To sort.
    await tapText(tester, 'Open To sort');
    expect(find.byType(ToSortPage), findsOne);
    expect(
      find.descendant(of: find.byType(ToSortPage), matching: find.text('Song')),
      findsOne,
    );
  });
}
