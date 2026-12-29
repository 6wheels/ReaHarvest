import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/state/infra/foreground.dart';
import 'package:reaharvest/state/library_catalog.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/shell/progress_popup.dart';
import 'package:reaharvest/ui/shell/quit_dialog.dart';
import 'package:reaharvest/ui/shell/tasks_zone.dart';
import 'package:reaharvest/ui/to_sort/to_sort_list.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart' hide Title;
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'foreground_shell.dart';
import 'helpers.dart';

const _alice = MemberId('alice');
const _collab = LibraryEntry(
  id: LibraryId('collab'),
  displayName: 'Collab',
  workspaceRoot: '/music/Workspace',
  repositoryRoot: '/drive/Collab',
);

/// Finishes in a foreground task that lasts until [end], then fails with
/// [failure], if any.
class _Catalog extends LibraryCatalog {
  _Catalog(super.ref);

  late Completer<void> end;
  Object? failure;

  @override
  Future<void> finish(LibraryId id) => ref
      .read(tasksProvider.notifier)
      .run(
        (_) => 'Finish',
        (_) async {
          await end.future;
          if (failure case final failure?) throw failure;
        },
        foreground: true,
        quiet: true,
      );
}

/// "Finish the organization", from its button to the main view.
void main() {
  late ProviderContainer container;
  late _Catalog catalog;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(identity: const LocalIdentity(_alice, 'Alice')),
        ),
        settingsProvider.overrideWith(MemorySettings.new),
        libraryCatalogProvider.overrideWith((ref) => catalog = _Catalog(ref)),
        toSortProvider.overrideWithValue([
          (
            entry: _collab,
            source: RootKind.repository,
            library: Library(
              id: _collab.id,
              mode: LibraryMode.collab,
              layout: Layout.classic(),
              collab: CollabSettings(
                groupId: const GroupId('G'),
                createdBy: _alice,
                ready: false,
              ),
              members: const [Member(_alice, 'Alice')],
            ),
            scan: ScanResult(),
          ),
        ]),
      ],
    );
    addTearDown(container.dispose);
  });

  /// Opens "To sort" over the main view, then confirms the end.
  Future<void> confirm(WidgetTester tester, [Object? failure]) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpShell(tester, container, const Text('Main view'));
    unawaited(
      appNavigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: ToSortList()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    container.read(libraryCatalogProvider);
    catalog
      ..end = Completer<void>()
      ..failure = failure;
    await tester.tap(find.text('Finish the organization…'));
    await transition(tester);
    await tester.tap(find.text('Finish'));
    await transition(tester);
    expect(tester.widget<ConfirmDialog>(find.byType(ConfirmDialog)).busy, true);
  }

  /// Ends the task, once its popup shows when [popup].
  Future<void> end(WidgetTester tester, {required bool popup}) async {
    if (popup) {
      await tester.pump(foregroundPopupDelay);
      await transition(tester);
      expect(find.byType(ProgressPopup), findsOne);
    }
    catalog.end.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(ConfirmDialog), findsNothing);
    expect(find.byType(ProgressPopup), findsNothing);
  }

  List<String> notices() => [
    for (final t in container.read(tasksProvider))
      if (t.state == TaskState.failed) t.id.toString(),
  ];

  testWidgets('goes back under the quit question, which stays', (tester) async {
    await confirm(tester);
    container.read(foregroundPhaseProvider.notifier).showNow();
    bool? quit;
    unawaited(confirmQuit(container.read(tasksProvider)).then((q) => quit = q));
    await transition(tester);
    await end(tester, popup: false);
    expect(find.byType(QuitDialog), findsOne);
    expect(quit, isNull, reason: 'not answered');
    expect(find.byType(ToSortList), findsNothing);
    await tester.tap(find.text('Keep running'));
    await transition(tester);
    expect(quit, isFalse);
    expect(find.text('Main view'), findsOne);
  });

  for (final popup in [false, true]) {
    final when = popup ? 'after its popup' : 'before its popup';

    testWidgets('goes back to the main view, $when', (tester) async {
      await confirm(tester);
      await end(tester, popup: popup);
      expect(find.byType(ToSortList), findsNothing);
      expect(find.text('Main view'), findsOne);
    });

    testWidgets('stays when it fails, $when', (tester) async {
      await confirm(tester, StateError('boom'));
      await end(tester, popup: popup);
      expect(find.byType(ToSortList), findsOne);
      expect(notices(), isNotEmpty);
    });

    testWidgets('stays when it is cancelled, $when', (tester) async {
      await confirm(tester, const TaskCancelled());
      await end(tester, popup: popup);
      expect(find.byType(ToSortList), findsOne);
      expect(notices(), isEmpty);
    });

    testWidgets('shows the report of a refusal, usable, $when', (tester) async {
      await confirm(
        tester,
        const FinishRefused(
          FinishProblem.inventoryGap,
          Report({
            ReportKind.fileLost: [ReportItem('Song/v1.rpp', 'missing')],
          }),
        ),
      );
      await end(tester, popup: popup);
      final report = find.text('Inventory check: files missing or changed');
      expect(report, findsOne);
      await tester.tap(find.text('Close'));
      await transition(tester);
      expect(report, findsNothing);
      expect(find.byType(ToSortList), findsOne);
    });
  }
}
