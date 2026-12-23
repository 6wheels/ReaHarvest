import 'dart:io';

import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/app.dart';
import 'package:reaharvest/state/library_catalog.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/ui/library/overview.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import 'harness.dart';

/// Real application on a throwaway library: the unsorted files of a title
/// are trashed or deleted from its detail (#180).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late String song;
  late ProviderContainer container;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('reaharvest_it_');
    final band = p.join(root.path, 'Band');
    song = p.join(band, 'Artist', 'Album', 'Song');
    Directory(p.join(song, 'Versions', 'v1')).createSync(recursive: true);
    File(fixture('tracks.rpp'))
        .copySync(p.join(song, 'Versions', 'v1', 'v1.rpp'));
    for (final (name, content) in [('a.txt', 'aa'), ('b.txt', 'b')]) {
      File(p.join(song, 'Unsorted', name))
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
    }

    final data = p.join(root.path, 'data');
    Directory(data).createSync();
    final settingsFile = SettingsFile(p.join(data, 'settings.json'));
    final indexPath = p.join(data, 'index.sqlite');
    await createIndex(indexPath);
    container = ProviderContainer(
      overrides: [
        settingsFileProvider.overrideWithValue(settingsFile),
        initialSettingsProvider.overrideWithValue(
          AppSettings(
            identity: LocalIdentity(MemberId.generate(), 'Tester'),
            language: 'en',
          ),
        ),
        indexPathProvider.overrideWithValue(indexPath),
        localIndexProvider.overrideWithValue(
          LocalIndex.open(indexPath, readOnly: true),
        ),
        defaultReaperResourcesProvider.overrideWithValue(
          p.join(root.path, 'resources'),
        ),
        reaperStatusProvider.overrideWithValue(
          () async => ReaperStatus.notRunning,
        ),
        logFolderProvider.overrideWithValue(p.join(data, 'logs')),
      ],
    );
    await container
        .read(libraryCatalogProvider)
        .addLocal(folder: band, displayName: 'Band', layout: Layout.classic());
  });

  tearDown(() {
    container.read(localIndexProvider).close();
    container.dispose();
    root.deleteSync(recursive: true);
  });

  testWidgets('trashes or deletes the unsorted files of a title', (
    tester,
  ) async {
    addTearDown(() => Harness.screenshotOnFailure(tester));
    await Harness.fitWindow(tester);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const ReaHarvestApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tapText(tester, 'Song');
    await tester.tap(
      find.descendant(
        of: find.byType(Overview),
        matching: find.byTooltip('Open detail'),
      ),
    );
    await tester.pumpAndSettle();
    await waitForText(tester, 'UNSORTED');
    await tapText(tester, 'UNSORTED');
    expect(find.text('a.txt'), findsOne);
    expect(find.text('b.txt'), findsOne);

    // The first file goes to the trash of the title, after a confirmation.
    await tester.tap(
      find.widgetWithText(OutlinedButton, 'Move to the trash').first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Move “a.txt” to the trash?'), findsOne);
    await tester.tap(find.widgetWithText(FilledButton, 'Move to the trash'));
    await tester.pumpAndSettle();
    await waitFor(
      tester,
      () => File(p.join(song, '.trash', 'a.txt')).existsSync(),
      reason: 'file in the trash',
    );
    await waitFor(
      tester,
      () => find.text('a.txt').evaluate().isEmpty,
      reason: 'file gone from the list',
    );
    await waitFor(
      tester,
      () => !container.read(tasksProvider).last.isRunning,
      reason: 'task finished',
    );
    expect(File(p.join(song, 'Unsorted', 'a.txt')).existsSync(), isFalse);
    expect(File(p.join(song, 'Unsorted', 'b.txt')).existsSync(), isTrue);

    // The other one is deleted, after a confirmation naming it.
    await tester.tap(find.byTooltip('Delete permanently'));
    await tester.pumpAndSettle();
    expect(find.text('Delete “b.txt” permanently?'), findsOne);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete permanently'));
    await tester.pumpAndSettle();
    await waitFor(
      tester,
      () => !File(p.join(song, 'Unsorted', 'b.txt')).existsSync(),
      reason: 'file deleted',
    );
    expect(File(p.join(song, '.trash', 'b.txt')).existsSync(), isFalse);

    // Nothing left: the tab goes away.
    await waitFor(
      tester,
      () => find.text('UNSORTED').evaluate().isEmpty,
      reason: 'Unsorted tab hidden',
    );
    await waitFor(
      tester,
      () => !container.read(tasksProvider).last.isRunning,
      reason: 'task finished',
    );
  });
}
