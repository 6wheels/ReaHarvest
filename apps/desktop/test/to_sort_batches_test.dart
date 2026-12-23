import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/migration_actions.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/to_sort/to_sort_list.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'helpers.dart';

/// Migration actions whose batches end with [results], in order.
class _Migration extends MigrationActions {
  _Migration(super.ref, this.results);

  final List<Future<Report?> Function()> results;
  final fixed = <LibraryId>[];

  @override
  PlanPreview preview(
    LibraryId library,
    List<MigrationFix> fixes, {
    RootKind source = RootKind.workspace,
    void Function(PreviewProgress progress)? onProgress,
  }) => (
    plans: Future.value({
      for (final f in fixes)
        f.path: (operations: const <MediaOperation>[], blocked: const Report()),
    }),
    cancel: () async {},
  );

  @override
  Future<Report?> fix(
    LibraryId library,
    List<MigrationFix> fixes, {
    RootKind source = RootKind.workspace,
  }) {
    fixed.add(library);
    return results.removeAt(0)();
  }
}

/// Library [id] with one title to sort.
ToSortLibrary _library(String id) => (
  entry: LibraryEntry(
    id: LibraryId(id),
    displayName: id,
    workspaceRoot: '/music/$id',
  ),
  source: RootKind.workspace,
  library: Library(
    id: LibraryId(id),
    mode: LibraryMode.local,
    layout: Layout.classic(),
  ),
  scan: ScanResult(
    candidates: [
      ScanCandidate(
        root: 'Artist/Album/Song',
        versions: [
          Version(fileName: 'v1.rpp', modified: DateTime(2026), size: 0),
        ],
        issues: const Report({
          ReportKind.projectInTitleFolder: [
            ReportItem('Artist/Album/Song/v1.rpp'),
          ],
        }),
      ),
    ],
  ),
);

void main() {
  /// Fixes everything of three libraries, their batches ending with
  /// [results]; returns the libraries fixed and the notices.
  Future<(List<LibraryId>, int)> fixAll(
    WidgetTester tester,
    List<Future<Report?> Function()> results,
  ) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late _Migration migration;
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(identity: const LocalIdentity(MemberId('M'), 'Me')),
        ),
        settingsProvider.overrideWith(MemorySettings.new),
        toSortProvider.overrideWithValue([
          for (final id in ['one', 'two', 'three']) _library(id),
        ]),
        migrationActionsProvider.overrideWith(
          (ref) => migration = _Migration(ref, results),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: ToSortList()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix 3 items').last);
    await tester.pumpAndSettle();
    return (migration.fixed, container.read(tasksProvider).length);
  }

  const one = LibraryId('one');
  const two = LibraryId('two');

  testWidgets('fixes each library, whatever its report', (tester) async {
    const failed = Report({
      ReportKind.fixFailed: [ReportItem('Artist/Album/Song')],
    });
    final (fixed, _) = await fixAll(tester, [
      () async => failed,
      () async => const Report(),
      () async => const Report(),
    ]);
    expect(fixed, [one, two, const LibraryId('three')]);
  });

  testWidgets('a batch without report stops the next ones', (tester) async {
    final (fixed, notices) = await fixAll(tester, [
      () async => const Report(),
      () async => null,
    ]);
    expect(fixed, [one, two]);
    expect(notices, 0);
  });

  testWidgets('a batch that throws is notified and stops the next ones', (
    tester,
  ) async {
    final (fixed, notices) = await fixAll(tester, [
      () async => throw StateError('busy'),
    ]);
    expect(fixed, [one]);
    expect(notices, 1);
  });
}
