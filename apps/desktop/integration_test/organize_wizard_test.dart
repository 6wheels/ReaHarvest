import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/ui/library_setup/first_run_wizard.dart';
import 'package:reaharvest/ui/to_sort/to_sort_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'harness.dart';

/// The wizard "Organize a collaboration folder" (SPEC §5.1, §5.8 step 1,
/// #89): from the first run to the "To sort" page, the folder of a band
/// organized in place: `flutter test integration_test/organize_wizard_test.dart
/// -d windows`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUp(() => h = Harness());

  tearDown(() => h.dispose());

  /// Chooses the repository then the workspace folder, in the folders step.
  Future<void> chooseFolders(
    WidgetTester tester,
    String repository,
    String workspace,
  ) async {
    h.picks.add(repository);
    await tester.tap(find.text('Choose…').first);
    await tester.pumpAndSettle();
    h.picks.add(workspace);
    await tester.tap(find.text('Choose…').last);
    await tester.pumpAndSettle();
  }

  testWidgets('organizes the folder of a band, then opens To sort', (
    tester,
  ) async {
    final repository = h.path('Drive/Band');
    final workspace = h.path('Work/Band');
    Directory(workspace).createSync(recursive: true);
    h.copyCleanProject('Drive/Band/Artist/Album/Song/Versions/v1/v1.rpp');
    h.copyCleanProject('Drive/Band/Artist/Album/Tune/Versions/v1/v1.rpp');

    // First run: name, then the choice step offers the wizard.
    await h.start(tester);
    expect(find.byType(FirstRunWizard), findsOne);
    await tester.enterText(find.byType(TextField), 'Alice');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Organize a collaboration folder');
    await tapText(tester, 'Continue');
    expect(find.text('STEP 1 OF 5'), findsOne);

    // Back to the choice step, then in again: the wizard starts afresh.
    await tapText(tester, 'Back');
    expect(find.text('Your first library'), findsOne);
    await tapText(tester, 'Continue');

    // 1. Name: required.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), 'Band');
    await tester.pumpAndSettle();
    await tapText(tester, 'Continue');
    // 2. Folders: a repository already holding a library is refused.
    final held = h.path('Held');
    Directory(held).createSync();
    await tester.runAsync(
      () => writeLibrary(
        MountedFolderStorage(held),
        Library(
          id: LibraryId.generate(),
          mode: LibraryMode.local,
          layout: Layout.classic(),
        ),
      ),
    );
    h.picks.add(held);
    await tester.tap(find.text('Choose…').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('already holds a ReaHarvest library'), findsOne);
    expect(Directory(p.join(held, '.collab')).existsSync(), isFalse);
    await chooseFolders(tester, repository, workspace);
    expect(find.textContaining('already holds'), findsNothing);
    await tapText(tester, 'Continue');

    // 3. Members: the local member first, then a second one.
    expect(find.text('STEP 3 OF 5'), findsOne);
    expect(find.widgetWithText(TextField, 'Alice'), findsOne);
    expect(find.byTooltip('Remove this member'), findsNothing);
    await tapText(tester, 'Add a member');
    await tester.enterText(find.byType(TextField).last, 'Bob');
    await tester.pumpAndSettle();
    await tapText(tester, 'Continue');

    // 4. Organization and known values found in the repository.
    expect(find.text('STEP 4 OF 5'), findsOne);
    await waitForText(tester, 'Artist');
    await tapText(tester, 'Continue');

    // 5. Summary: nothing is written yet.
    expect(find.text('STEP 5 OF 5'), findsOne);
    expect(File(p.join(repository, '.library.json')).existsSync(), isFalse);
    await tapText(tester, 'Organize');
    await waitFor(
      tester,
      () => h.settings.libraries.isNotEmpty,
      reason: 'library added',
    );

    final entry = h.settings.libraries.single;
    expect(entry.repositoryRoot, repository);
    expect(entry.workspaceRoot, workspace);
    final library = (await tester.runAsync(
      () => readLibrary(MountedFolderStorage(repository)),
    ))!;
    expect(library.mode, LibraryMode.collab);
    expect(library.collab!.ready, isFalse);
    expect(library.collab!.createdBy, h.settings.identity.memberId);
    expect(library.members.map((m) => m.name), ['Alice', 'Bob']);
    expect(library.knownValues.paths, isNotEmpty);
    final clientId = h.settings.clientId!;
    final client = File(
      p.join(
        repository,
        '.collab',
        h.settings.identity.memberId,
        clientId,
        'client.json',
      ),
    );
    expect(
      (jsonDecode(client.readAsStringSync()) as Map)['computerName'],
      isNotEmpty,
    );
    expect((await h.savedSettings()).clientId, clientId);

    // The full scan runs as a task.
    await waitFor(
      tester,
      () => h.tasks.isNotEmpty && h.tasks.every((t) => !t.isRunning),
      reason: 'scan done',
    );

    // REAPER step follows, "To sort" opens at its end.
    expect(find.text('STEP 3 OF 3'), findsOne);
    await tapText(tester, 'Finish');
    expect(find.byType(FirstRunWizard), findsNothing);
    expect(find.byType(ToSortPage), findsOne);
    // The repository of the library, with its candidates.
    await waitFor(
      tester,
      () => find.textContaining('Band — Repository').evaluate().isNotEmpty,
      reason: 'candidates of the repository',
    );
    expect(find.textContaining('Song'), findsWidgets);
  });
}
