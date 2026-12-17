import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reaharvest/ui/library_setup/first_run_wizard.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/to_sort/to_sort_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'harness.dart';

/// The end of the organization of a collaboration folder (SPEC §5.8 step 6,
/// #182): "To sort" reopens until the creator finishes the organization,
/// which makes the library joinable and leaves the items left in "To sort":
/// `flutter test integration_test/finish_organization_test.dart -d windows`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUp(() => h = Harness());

  tearDown(() => h.dispose());

  Future<Library> readRepository(
    WidgetTester tester,
    String repository,
  ) async => (await tester.runAsync(
    () => readLibrary(MountedFolderStorage(repository)),
  ))!;

  testWidgets('finishes the organization, keeping the items left in To sort', (
    tester,
  ) async {
    final repository = h.path('Drive/Band');
    final workspace = h.path('Work/Band');
    Directory(workspace).createSync(recursive: true);
    h.copyCleanProject('Drive/Band/Artist/Album/Tune/Versions/v1/v1.rpp');
    // A project left in a title folder: stays to sort.
    h.copyFixture('render.rpp', 'Drive/Band/Artist/Album/Song/v1.rpp');

    await h.writeSettings();
    await h.start(tester);
    // Without library, the first-run wizard shows: the member is past it.
    h.container.read(wizardActiveProvider.notifier).close();
    await tester.pumpAndSettle();
    final me = h.settings.identity.memberId;
    final organizing = h.catalog.organize(
      displayName: 'Band',
      repository: repository,
      workspace: workspace,
      layout: Layout.classic(),
      knownValues: const [
        KnownValue('Artist', [KnownValue('Album')]),
      ],
      members: [Member(me, 'Tester')],
      creator: me,
    );
    await tester.runAsync(() => organizing);
    await waitFor(
      tester,
      () => h.tasks.isNotEmpty && h.tasks.every((t) => !t.isRunning),
      reason: 'scan done',
    );

    // The library is being organized: "To sort" opens, with the button.
    await waitFor(
      tester,
      () => find.byType(ToSortPage).evaluate().isNotEmpty,
      reason: 'To sort opened',
    );
    await waitForText(tester, 'Finish the organization…');
    expect((await readRepository(tester, repository)).collab!.ready, isFalse);

    // Also after a restart.
    await h.restart(tester);
    await waitFor(
      tester,
      () => find.byType(ToSortPage).evaluate().isNotEmpty,
      reason: 'To sort reopened',
    );
    await waitForText(tester, 'Finish the organization…');

    // Cancelled: nothing is written.
    await tapText(tester, 'Finish the organization…');
    expect(find.textContaining('The members will be able to join'), findsOne);
    await tapText(tester, 'Cancel');
    expect((await readRepository(tester, repository)).collab!.ready, isFalse);

    // Confirmed: ready, back to the main view.
    await tapText(tester, 'Finish the organization…');
    await tapText(tester, 'Finish');
    await waitFor(
      tester,
      () => find.byType(ToSortPage).evaluate().isEmpty,
      reason: 'back to the main view',
    );
    final library = await readRepository(tester, repository);
    expect(library.collab!.ready, isTrue);
    expect(library.collab!.createdBy, me);
    expect(library.members.single.name, 'Tester');
    expect(library.knownValues.paths, isNotEmpty);

    // The items left stay in "To sort".
    final pill = find.byWidgetPredicate(
      (w) => w is Pill && w.label == 'To sort',
    );
    await waitFor(
      tester,
      () => pill.evaluate().isNotEmpty,
      reason: 'To sort counter',
    );
    await tester.tap(pill);
    await tester.pumpAndSettle();
    await waitForText(tester, 'Song');
    expect(find.text('Finish the organization…'), findsNothing);

    // The application no longer reopens it.
    await h.restart(tester);
    await tester.pumpAndSettle();
    expect(find.byType(ToSortPage), findsNothing);
  });
}
