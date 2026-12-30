import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/versions/trash_view.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart' as domain;
import 'package:reaharvest_domain/reaharvest_domain.dart' hide Title;

const _folder = 'Artist/Song/.trash/old take';
const _score = 'Artist/Song/.trash/score.pdf';

final _title = domain.Title(
  id: const NodeId('t'),
  libraryId: const LibraryId('l'),
  path: 'Artist/Song',
  levels: const {'title': 'Song'},
  source: RootKind.workspace,
  versions: const [],
);

final _entries = [
  StorageEntry(
    path: _folder,
    isDirectory: true,
    size: 4096,
    modified: DateTime(2026, 11, 20),
  ),
  StorageEntry(
    path: _score,
    isDirectory: false,
    size: 2048,
    modified: DateTime(2026, 11, 21),
  ),
];

class _Fake extends VersionActions {
  _Fake(super.ref, this.purged);

  final List<List<String>> purged;
  Object? failure;

  @override
  Future<void> purge(domain.Title title, List<String> paths) async {
    if (failure case final failure?) throw failure;
    purged.add(paths);
  }
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(TrashView)));

/// State of each notice of the tasks zone.
List<TaskState> _notices(WidgetTester tester) => [
  for (final t in _container(tester).read(tasksProvider)) t.state,
];

/// Label [text] of a button of the open dialog.
Finder _inDialog(String text) =>
    find.descendant(of: find.byType(AlertDialog), matching: find.text(text));

/// Expects the button labelled [action] in the dialog to be on the error color.
void _expectDangerStyle(WidgetTester tester, String action) {
  final label = _inDialog(action);
  final material = tester.widget<Material>(
    find.ancestor(of: label, matching: find.byType(Material)).first,
  );
  expect(material.color, Theme.of(tester.element(label)).colorScheme.error);
}

void main() {
  late List<List<String>> purged;

  /// Shows the trash, then asks for a purge with [button].
  Future<void> ask(WidgetTester tester, Finder button) async {
    purged = [];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tasksProvider.overrideWith(TasksNotifier.new),
          trashProvider.overrideWith((ref, id) async => _entries),
          versionActionsProvider.overrideWith((ref) => _Fake(ref, purged)),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: TrashView(_title)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  for (final (name, button, action, paths) in [
    (
      'the whole trash',
      find.text('Empty the trash'),
      'Empty the trash',
      [_folder, _score],
    ),
    (
      'one entry',
      find.byTooltip('Delete permanently').last,
      'Delete permanently',
      [_score],
    ),
  ]) {
    group('purge of $name', () {
      testWidgets('is confirmed with the danger style', (tester) async {
        await ask(tester, button);
        _expectDangerStyle(tester, action);
      });

      testWidgets('does nothing when cancelled', (tester) async {
        await ask(tester, button);
        await tester.tap(_inDialog('Cancel'));
        await tester.pumpAndSettle();
        expect(purged, isEmpty);
        expect(_notices(tester), isEmpty);
      });

      for (final (failure, levels) in [
        (const TaskCancelled(), <TaskState>[]),
        (StateError('boom'), [TaskState.failed]),
      ]) {
        testWidgets('is not told as done after $failure', (tester) async {
          await ask(tester, button);
          (_container(tester).read(versionActionsProvider) as _Fake).failure =
              failure;
          await tester.tap(_inDialog(action));
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsNothing);
          expect(_notices(tester), levels);
        });
      }

      testWidgets('purges exactly what was asked once confirmed', (
        tester,
      ) async {
        await ask(tester, button);
        await tester.tap(_inDialog(action));
        await tester.pumpAndSettle();
        expect(purged, [paths]);
        expect(_notices(tester), [TaskState.done]);
      });
    });
  }
}
