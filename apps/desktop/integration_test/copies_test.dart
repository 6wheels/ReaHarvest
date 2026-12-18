import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/ui/to_sort/to_sort_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_rpp/reaharvest_rpp.dart';

import 'harness.dart';

/// Copies of projects and of version folders, reported only (#23, SPEC
/// §3.0): the scan report, the versions of a title, the "To sort" card of a
/// candidate, never adopted by its fix: `flutter test
/// integration_test/copies_test.dart -d windows`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUp(() => h = Harness());

  tearDown(() => h.dispose());

  const song = 'Band/Artist/Album/Song';

  /// Whether the project [path] holds a version id.
  bool adopted(String path) =>
      File(path).readAsStringSync().contains('VERSIONID');

  testWidgets('reports the copies without adopting them', (tester) async {
    // A title with a project copy beside its version and a copied version
    // folder, all sharing one version id.
    final take = h.copyCleanProject('$song/Versions/take/take.RPP');
    final file = File(take);
    file.writeAsStringSync(
      setExtState(
        file.readAsStringSync(),
        VersionMetadata.section,
        VersionMetadata(id: VersionId.generate()).toExtState(),
      ),
    );
    file.copySync(h.path('$song/Versions/take/take (1).RPP'));
    Directory(h.path('$song/Versions/take (1)')).createSync();
    file.copySync(h.path('$song/Versions/take (1)/take.RPP'));
    // A candidate above the title level: a project and its copy.
    h.copyCleanProject('Band/Artist/loose.rpp');
    final copy = h.copyFixture('render.rpp', 'Band/Artist/loose (1).rpp');

    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    final before = h.tasks.length;
    final adding = h.catalog.addLocal(
      folder: h.path('Band'),
      displayName: 'Band',
      layout: Layout.classic(),
    );
    await waitFor(
      tester,
      () => h.tasks.length > before && !h.tasks.last.isRunning,
      reason: 'library scanned',
    );
    await adding;
    await tester.pumpAndSettle();

    // The scan report lists the three copies.
    await waitForText(tester, 'Copied projects · 3');
    await tapText(tester, 'Close');

    // The project copy is no version; the copied folder stays one.
    final versions = [
      for (final v in h.container.read(titlesProvider).single.versions)
        v.fileName,
    ];
    expect(versions, ['Versions/take (1)/take.RPP', 'Versions/take/take.RPP']);

    // The cards of "To sort" show the copies.
    await tester.tap(find.textContaining('TO SORT //'));
    await tester.pumpAndSettle();
    Finder inPage(Finder f) =>
        find.descendant(of: find.byType(ToSortPage), matching: f);
    await showToSort(tester, inPage(find.text('Copied projects · 2')));
    await showToSort(tester, inPage(find.text('Copied projects · 1')));

    // Fixing the candidate adopts its project, not the copy.
    await tester.tap(inPage(find.text('Artist')));
    await tester.pumpAndSettle();
    await tapText(tester, 'Fix…');
    final batch = h.tasks.length;
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Fix 1 item'),
      ),
    );
    await waitFor(
      tester,
      () => h.tasks.length > batch && !h.tasks[batch].isRunning,
      reason: 'batch done',
    );
    await tapText(tester, 'Close');
    expect(
      adopted(h.path('Band/Artist/_Unassigned/loose/Versions/loose/loose.rpp')),
      isTrue,
    );
    expect(File(copy).existsSync(), isTrue);
    expect(adopted(copy), isFalse);
  });
}
