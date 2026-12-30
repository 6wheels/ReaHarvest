import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/versions/unsorted_view.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart' as domain;
import 'package:reaharvest_domain/reaharvest_domain.dart' hide Title;
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_env.dart';

class _Fake extends VersionActions {
  _Fake(super.ref);

  final calls = <String>[];
  Object? failure;

  Future<void> _call(String call) async {
    if (failure case final failure?) throw failure;
    calls.add(call);
  }

  @override
  Future<void> trashUnsortedFile(domain.Title title, String path) =>
      _call('trash $path');

  @override
  Future<void> deleteUnsortedFile(domain.Title title, String path) =>
      _call('delete $path');
}

void main() {
  group('actions', () {
    setUpLibraryEnv();

    String unsorted(String song, String name, String content) {
      final file = File(p.join(song, 'Unsorted', name))
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
      return file.path;
    }

    test('trashes then deletes the unsorted files of a title', () async {
      final song = await bandWithSong();
      unsorted(song, 'a.txt', 'aa');
      unsorted(song, 'b.txt', 'b');
      final id = title().id;
      final dir = title().path;
      expect(await container.read(unsortedProvider(id).future), hasLength(2));

      await versions.trashUnsortedFile(title(), '$dir/Unsorted/a.txt');
      expect(File(p.join(song, '.trash', 'a.txt')).existsSync(), isTrue);
      expect(File(p.join(song, 'Unsorted', 'a.txt')).existsSync(), isFalse);
      // The title is rescanned: its trash holds the file.
      expect(title().trashSize, 2);

      await versions.deleteUnsortedFile(title(), '$dir/Unsorted/b.txt');
      expect(File(p.join(song, 'Unsorted', 'b.txt')).existsSync(), isFalse);
      expect(File(p.join(song, '.trash', 'b.txt')).existsSync(), isFalse);
      expect(await container.read(unsortedProvider(id).future), isEmpty);
    });

    test('refuses a file that is not unsorted', () async {
      final song = await bandWithSong();
      final dir = title().path;
      await expectLater(
        versions.deleteUnsortedFile(title(), '$dir/v1/v1.rpp'),
        throwsArgumentError,
      );
      expect(
        File(p.join(song, 'Versions', 'v1', 'v1.rpp')).existsSync(),
        isTrue,
      );
    });

    Future<LibraryId> collab(MemberId? createdBy) async {
      final repository = folder('Repository');
      final library = Library(
        id: LibraryId.generate(),
        mode: LibraryMode.collab,
        layout: Layout.classic(),
        collab: CollabSettings(
          groupId: GroupId.generate(),
          createdBy: createdBy,
        ),
      );
      await writeLibrary(MountedFolderStorage(repository), library);
      final version = p.join(repository, 'Artist', 'Album', 'Song', 'v1');
      Directory(version).createSync(recursive: true);
      File('../../test/fixtures/tracks.rpp')
          .copySync(p.join(version, 'v1.rpp'));
      // The repository is never written by a scan: its nodes are there.
      final storage = MountedFolderStorage(repository);
      for (final (dir, level) in [
        ('Artist', 'artist'),
        ('Artist/Album', 'album'),
        ('Artist/Album/Song', 'title'),
      ]) {
        await writeNodeFile(storage, dir, NodeFile(NodeId.generate(), level));
      }
      unsorted(p.dirname(version), 'a.txt', 'a');
      await container
          .read(settingsProvider.notifier)
          .change(
            (s) => s.addLibrary(
              LibraryEntry(
                id: library.id,
                displayName: 'Collab',
                workspaceRoot: folder('Workspace'),
                repositoryRoot: repository,
              ),
            ),
          );
      await scans.scanAll();
      return library.id;
    }

    test('the creator handles the unsorted files of the repository, in '
        'place', () async {
      final me = container.read(settingsProvider).identity.memberId;
      final id = await collab(me);
      final t = title();
      expect(t.source, RootKind.repository);
      expect(container.read(canHandleUnsortedProvider(id)), isTrue);
      expect(await container.read(unsortedProvider(t.id).future), hasLength(1));

      await versions.trashUnsortedFile(t, '${t.path}/Unsorted/a.txt');

      final repository = container
          .read(settingsProvider)
          .library(id)!
          .repositoryRoot!;
      expect(
        File(p.join(repository, t.path, '.trash', 'a.txt')).existsSync(),
        isTrue,
      );
    });

    test('another member leaves them untouched', () async {
      final id = await collab(const MemberId('someone-else'));
      final t = title();
      expect(container.read(canHandleUnsortedProvider(id)), isFalse);

      await expectLater(
        versions.deleteUnsortedFile(t, '${t.path}/Unsorted/a.txt'),
        throwsStateError,
      );
      final repository = container
          .read(settingsProvider)
          .library(id)!
          .repositoryRoot!;
      expect(
        File(p.join(repository, t.path, 'Unsorted', 'a.txt')).existsSync(),
        isTrue,
      );
    });

    test('an unknown library is not allowed', () {
      expect(
        container.read(canHandleUnsortedProvider(const LibraryId('none'))),
        isFalse,
      );
    });

    test('a library without creator is not restricted', () async {
      final id = await collab(null);
      expect(container.read(canHandleUnsortedProvider(id)), isTrue);
    });
  });

  group('view', () {
    const lib = LibraryId('l');
    final title = domain.Title(
      id: const NodeId('t'),
      libraryId: lib,
      path: 'Artist/Song',
      levels: const {'title': 'Song'},
      source: RootKind.workspace,
      versions: const [],
    );
    final files = [
      StorageEntry(
        path: 'Artist/Song/Unsorted/notes.txt',
        isDirectory: false,
        size: 2048,
        modified: DateTime(2026, 11, 20),
      ),
    ];
    late _Fake fake;
    late ProviderContainer container;

    Future<void> pump(WidgetTester tester, {bool editable = true}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tasksProvider.overrideWith(TasksNotifier.new),
            unsortedProvider.overrideWith((ref, id) async => files),
            canHandleUnsortedProvider.overrideWith((ref, id) => editable),
            versionActionsProvider.overrideWith((ref) => fake = _Fake(ref)),
          ],
          child: MaterialApp(
            theme: buildTheme(Brightness.dark),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: UnsortedView(title)),
          ),
        ),
      );
      container = ProviderScope.containerOf(
        tester.element(find.byType(UnsortedView)),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('lists the files, the asset action disabled', (tester) async {
      await pump(tester);
      expect(find.text('notes.txt'), findsOneWidget);
      expect(find.text('2.0 KB'), findsOneWidget);
      final asset = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'File as an asset'),
      );
      expect(asset.onPressed, isNull);
    });

    testWidgets('moves a file to the trash after a confirmation', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(
        find.widgetWithText(OutlinedButton, 'Move to the trash'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Move “notes.txt” to the trash?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Move to the trash'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['trash Artist/Song/Unsorted/notes.txt']);
      expect(container.read(tasksProvider), isNotEmpty);
    });

    testWidgets('deletes a file only once confirmed, naming it', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Delete permanently'));
      await tester.pumpAndSettle();
      expect(find.text('Delete “notes.txt” permanently?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(fake.calls, isEmpty);

      await tester.tap(find.byTooltip('Delete permanently'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete permanently'));
      await tester.pumpAndSettle();
      expect(fake.calls, ['delete Artist/Song/Unsorted/notes.txt']);
    });

    for (final (failure, states) in [
      (const TaskCancelled(), <TaskState>[]),
      (StateError('boom'), [TaskState.failed]),
    ]) {
      testWidgets('is not told as done after $failure', (tester) async {
        await pump(tester);
        container.read(versionActionsProvider);
        fake.failure = failure;
        await tester.tap(find.byTooltip('Delete permanently'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(FilledButton, 'Delete permanently'),
        );
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect([
          for (final t in container.read(tasksProvider)) t.state,
        ], states);
      });
    }

    testWidgets('is read only for a member who may not handle it', (
      tester,
    ) async {
      await pump(tester, editable: false);
      expect(find.text('notes.txt'), findsOneWidget);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.byTooltip('Delete permanently'), findsNothing);
      expect(
        find.text('Only the creator of the library handles these files.'),
        findsOneWidget,
      );
    });
  });
}
