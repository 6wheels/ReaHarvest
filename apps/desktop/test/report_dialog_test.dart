import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/report_paths.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/dialogs/report_dialog.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart' show xxh3Hasher;
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_env.dart';

void main() {
  for (final (language, label, hint) in [
    (
      'en',
      'Undo refused: copies missing or damaged',
      'Each file needs the copy shown under it. Put a sound version of that '
          'copy back at the same place (version history of your cloud '
          'service). The undo is offered again at the next start or the next '
          'fix.',
    ),
    (
      'fr',
      'Annulation refusée : copies manquantes ou abîmées',
      'Chaque fichier a besoin de la copie indiquée sous son nom. Remettez '
          'une version saine de cette copie au même endroit (historique des '
          "versions de votre service cloud). L'annulation est proposée de "
          'nouveau au prochain démarrage ou à la prochaine correction.',
    ),
  ]) {
    testWidgets('a refused undo shows the copies to put back ($language)', (
      tester,
    ) async {
      const copy = '.migration/s/originals/Song/a.rpp';
      final report = rootedReport(
        'library',
        const Report({
          ReportKind.undoFailed: [ReportItem('Song')],
          ReportKind.undoCopyUnusable: [ReportItem('Song/a.rpp', copy)],
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          locale: Locale(language),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: [
            ...AppLocalizations.localizationsDelegates,
            GlobalMaterialLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showReport(context, 'Undo', report),
              child: const Text('open'),
            ),
          ),
        ),
      );
      // Never settles: the light of an error blinks.
      Future<void> tap(Finder finder) async {
        await tester.tap(finder);
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      await tap(find.text('open'));
      expect(find.text(hint), findsNothing);
      await tap(find.text('$label · 1'));

      expect(find.text(hint), findsOneWidget);
      final file = p.join('library', 'Song', 'a.rpp');
      final copied = p.joinAll(['library', ...copy.split('/')]);
      expect(find.text('$file\n$copied'), findsOneWidget);
    });
  }

  group('the undo of an interrupted fix', () {
    setUpLibraryEnv();

    test('refused, ends as a failed task whose report opens', () async {
      final song = await bandWithSong();
      final library = container.read(settingsProvider).libraries.single;
      const path = 'Artist/Album/Song/Versions/v1/v1.rpp';
      final storage = MountedFolderStorage(library.libraryRoot);
      final started = Migration.start(storage);
      await started.inventory.take(xxh3Hasher(storage));
      await started.journal.startFix('organizeTitle', 'Artist/Album/Song');
      await started.storage.write(path, Stream.value([65]));
      final copy = File(
        p.joinAll([
          library.libraryRoot,
          ...started.inventory.originalPath(path).split('/'),
        ]),
      );
      final sound = copy.readAsBytesSync();
      copy.writeAsBytesSync([...sound]..[0] ^= 1);

      final report = await migration.undoInterruptedFix(library.id);

      final project = File(p.join(song, 'Versions', 'v1', 'v1.rpp'));
      expect(report!.items, {
        ReportKind.undoFailed: [ReportItem(song)],
        ReportKind.undoCopyUnusable: [ReportItem(project.path, copy.path)],
      });
      final task = container.read(tasksProvider).last;
      expect(task.state, TaskState.failed);
      expect(task.openReport, isTrue);
      expect(task.report, same(report));
      expect(project.readAsBytesSync(), [65]);

      // The sound copy put back, the undo goes through.
      copy.writeAsBytesSync(sound);
      final undone = await migration.undoInterruptedFix(library.id);
      expect(undone!.items.keys, [ReportKind.fixUndone]);
      expect(project.readAsBytesSync(), sound);
    });
  });
}
