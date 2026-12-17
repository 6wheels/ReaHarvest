import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest/state/version_actions.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'library_env.dart';

void main() {
  setUpLibraryEnv();

  test('manages the versions of a title', () async {
    final song = await bandWithSong();
    File(p.join(song, 'Versions', 'v1', 'Media', 'kick.wav'))
      ..createSync(recursive: true)
      ..writeAsStringSync('x');

    expect(
      await versions.addVersion(title(), 'Song - a', ' a '),
      'Versions/Song - a/Song - a.RPP',
    );
    final blank = version('Song - a.RPP').metadata!;
    // No declared members: no owner (SPEC §4.2).
    expect((blank.owner, blank.label), (null, 'a'));
    expect(
      Directory(p.join(song, 'Versions', 'Song - a', 'Media')).existsSync(),
      isTrue,
    );
    await versions.addVersion(title(), 'copy', 'b', source: version('v1.rpp'));
    final copy = version('copy.rpp').metadata!;
    expect(copy.id, isNot(blank.id));
    expect(copy.label, 'b');
    expect(
      File(p.join(song, 'Versions', 'copy', 'Media', 'kick.wav')).existsSync(),
      isTrue,
    );
    // The size of a version is the one of its folder.
    expect(
      version('copy.rpp').size,
      File(p.join(song, 'Versions', 'copy', 'copy.rpp')).lengthSync() + 1,
    );

    expect(
      await versions.editVersion(
        title(),
        version('copy.rpp'),
        name: 'Song - c',
        label: 'c',
      ),
      'Versions/Song - c/Song - c.rpp',
    );
    final edited = version('Song - c.rpp').metadata!;
    expect((edited.id, edited.label), (copy.id, 'c'));
    expect(Directory(p.join(song, 'Versions', 'copy')).existsSync(), isFalse);

    // A label edit leaves the project byte for byte, with its date.
    final file = File(p.join(song, 'Versions', 'Song - c', 'Song - c.rpp'));
    final bytes = file.readAsBytesSync();
    final date = DateTime(2025, 3, 4);
    file.setLastModifiedSync(date);
    await versions.editVersion(
      title(),
      version('Song - c.rpp'),
      name: 'Song - c',
      label: 'd',
    );
    expect(version('Song - c.rpp').metadata!.label, 'd');
    expect(file.readAsBytesSync(), bytes);
    expect(file.lastModifiedSync(), date);

    await versions.setStatusOf(title(), version('Song - c.rpp'), 'mixing');
    expect(title().statusOf(version('Song - c.rpp')), 'mixing');
    expect(title().status, 'mixing');

    await versions.addTag(title(), ' live ');
    await versions.addTag(title(), 'Live');
    await versions.addTag(title(), 'standard C');
    expect(title().tags, ['live', 'standard C']);
    await versions.removeTag(title(), 'LIVE');
    expect(title().tags, ['standard C']);

    await versions.keepOnly(title(), [version('Song - c.rpp')]);
    expect(title().versions.map((v) => v.folder), ['Song - c']);

    await versions.trashVersion(title(), version('Song - c.rpp'));
    // Its versions all in the trash, the title stays.
    expect(title().versions, isEmpty);
    final trash = await container.read(trashProvider(title().id).future);
    const trashed = 'Artist/Album/Song/.trash';
    expect(
      trash.map((e) => e.path),
      unorderedEquals([
        '$trashed/v1',
        '$trashed/Song - a',
        '$trashed/Song - c',
      ]),
    );

    await versions.purge(title(), [for (final e in trash) e.path]);
    expect(Directory(p.join(song, '.trash', 'v1')).existsSync(), isFalse);
    expect(await container.read(trashProvider(title().id).future), isEmpty);
  });

  test('rescans the title when keeping only a version fails', () async {
    final song = await bandWithSong();
    Directory(p.join(song, 'Versions', 'v2')).createSync();
    File(p.join(song, 'Versions', 'v1', 'v1.rpp'))
        .copySync(p.join(song, 'Versions', 'v2', 'v2.rpp'));
    await scans.scanAll();
    final kept = version('v1.rpp');
    // Gone since the last scan: refused, nothing moved.
    Directory(p.join(song, 'Versions', 'v1')).deleteSync(recursive: true);

    await expectLater(versions.keepOnly(title(), [kept]), throwsStateError);

    expect(title().versions.map((v) => v.folder), ['v2']);
  });

  test(
    'moves a title, its new level values joining the known values',
    () async {
      final band = folder('Band');
      final song = p.join(band, 'Artist', 'Album', 'Song');
      Directory(p.join(song, 'Versions', 'v1')).createSync(recursive: true);
      File('../../test/fixtures/tracks.rpp')
          .copySync(p.join(song, 'Versions', 'v1', 'v1.rpp'));
      Directory(p.join(band, 'Artist', 'Other', 'Taken'))
          .createSync(recursive: true);
      await catalog.addLocal(
        folder: band,
        displayName: '',
        layout: Layout.classic(),
        knownValues: const [
          KnownValue('Artist', [KnownValue('Album'), KnownValue('Other')]),
        ],
      );
      final moved = title();

      // A position already taken is refused, nothing moves.
      await expectLater(
        versions.moveTo(moved, 'Artist/Other/Taken'),
        throwsA(isA<TitleTargetExistsException>()),
      );
      expect(Directory(p.join(song, 'Versions', 'v1')).existsSync(), isTrue);

      await versions.moveTo(moved, 'New Artist/Single/Song');

      expect(Directory(song).existsSync(), isFalse);
      expect(
        File(
          p.join(
            band,
            'New Artist',
            'Single',
            'Song',
            'Versions',
            'v1',
            'v1.rpp',
          ),
        ).existsSync(),
        isTrue,
      );
      expect(title().path, 'New Artist/Single/Song');
      final library = await readLibrary(MountedFolderStorage(band));
      expect(library!.knownValues.knows(['New Artist', 'Single']), isTrue);
    },
  );

  test('lists the project templates of a library', () async {
    final templates = Directory(
      p.join(root.path, 'resources', 'ProjectTemplates'),
    )..createSync(recursive: true);
    File(p.join(templates.path, 'band.RPP')).createSync();
    expect(
      await container.read(
        projectTemplatesProvider(LibraryId.generate()).future,
      ),
      [p.join(templates.path, 'band.RPP')],
    );
  });

  test('sets the render target of a version into its Renders (#84)', () async {
    final song = await bandWithSong();
    final file = File(p.join(song, 'Versions', 'v1', 'v1.rpp'));
    final date = DateTime(2020, 5, 6, 7, 8, 9);
    file.setLastModifiedSync(date);
    final before = file.readAsStringSync();
    await scans.scanAll();
    expect(index.issues(kind: ReportKind.renderFileForm), isNotEmpty);

    await versions.renderIntoRenders(title(), version('v1.rpp'));

    final after = file.readAsStringSync();
    expect(after, isNot(before));
    expect(after, contains('RENDER_FILE Renders'));
    expect(after.length - before.length, 'Renders'.length - 2);
    // Same size or not, the date is the one of the project (SPEC §4.2).
    expect(file.lastModifiedSync(), date);
    expect(index.issues(kind: ReportKind.renderFileForm), isEmpty);
  });

  test('adopts versions and separates manual duplicates', () async {
    final song = await bandWithSong();
    expect(version('v1.rpp').isAdopted, isFalse);

    await versions.adopt(title(), version('v1.rpp'), ' main ');
    final adopted = version('v1.rpp').metadata!;
    expect((adopted.owner, adopted.label), (null, 'main'));

    final dup = File(p.join(song, 'Versions', 'v1', 'v1.rpp'))
        .copySync(p.join(song, 'Versions', 'v1', 'dup.rpp'));
    final date = DateTime(2020, 5, 6, 7, 8, 9);
    dup.setLastModifiedSync(date);
    await scans.scanAll();
    expect(duplicateVersions(index.titles()).keys, [adopted.id]);

    await versions.separateDuplicate(title(), version('dup.rpp'));
    final separated = version('dup.rpp').metadata!;
    // Same size and date (SPEC §4.2): the rescan reads it again.
    expect(dup.lastModifiedSync(), date);
    expect(separated.id, isNot(adopted.id));
    expect((separated.label, separated.owner), ('main', null));
    expect(duplicateVersions(index.titles()), isEmpty);
  });

  test('keeps both changes of one node file asked together', () async {
    final song = await bandWithSong();
    Directory(p.join(song, 'Versions', 'v2')).createSync();
    File(p.join(song, 'Versions', 'v1', 'v1.rpp'))
        .copySync(p.join(song, 'Versions', 'v2', 'v2.rpp'));
    await scans.scanAll();
    await versions.adopt(title(), version('v1.rpp'), 'one');

    // Each one reads and writes the node file of the title: one after the
    // other in the turn of the library, neither is lost.
    await Future.wait([
      versions.adopt(title(), version('v2.rpp'), 'two'),
      versions.setStatusOf(title(), version('v1.rpp'), 'mixing'),
    ]);

    expect(version('v2.rpp').metadata!.label, 'two');
    expect(title().statusOf(version('v1.rpp')), 'mixing');
    expect(version('v1.rpp').metadata!.label, 'one');
  });

  test('owns the versions of the local member once declared', () async {
    final song = await bandWithSong();
    final entry = container.read(settingsProvider).libraries.single;
    await catalog.setMembers(entry, const [Member(MemberId('M'), 'Me')]);

    await versions.addVersion(title(), 'b', 'b');
    expect(version('b.RPP').metadata!.owner, const MemberId('M'));
    File(p.join(song, 'Versions', 'b', 'b.RPP'))
        .copySync(p.join(song, 'Versions', 'b', 'c.RPP'));
    await scans.scanAll();
    await versions.separateDuplicate(title(), version('c.RPP'));
    expect(version('c.RPP').metadata!.owner, const MemberId('M'));
    expect(version('c.RPP').metadata!.label, 'b');
  });

  test('copies the fallback label of the original to its copy', () async {
    final song = await bandWithSong();
    await versions.adopt(title(), version('v1.rpp'), 'main');
    final id = version('v1.rpp').metadata!.id;
    // The node entry is gone (e.g. node file reset): label from the name.
    final root = container.read(settingsProvider).libraries.single.libraryRoot;
    await setVersionLabel(
      MountedFolderStorage(root),
      'Artist/Album/Song',
      id,
      null,
    );
    File(p.join(song, 'Versions', 'v1', 'v1.rpp'))
        .copySync(p.join(song, 'Versions', 'v1', 'v1 copy.rpp'));
    await scans.scanAll();
    expect(version('v1.rpp').metadata!.label, 'v1');

    await versions.separateDuplicate(title(), version('v1 copy.rpp'));
    expect(version('v1 copy.rpp').metadata!.label, 'v1');
  });

  test('keeps the shown label on a rename', () async {
    await bandWithSong();
    await versions.adopt(title(), version('v1.rpp'), 'main');
    final id = version('v1.rpp').metadata!.id;
    final root = container.read(settingsProvider).libraries.single.libraryRoot;
    await setVersionLabel(
      MountedFolderStorage(root),
      'Artist/Album/Song',
      id,
      null,
    );
    await scans.scanAll();
    // Shown from the folder name fallback, confirmed unchanged in the
    // dialog.
    expect(version('v1.rpp').metadata!.label, 'v1');

    await versions.editVersion(
      title(),
      version('v1.rpp'),
      name: 'final',
      label: 'v1',
    );
    expect(version('final.rpp').fileName, 'Versions/final/final.rpp');
    expect(version('final.rpp').metadata!.label, 'v1');
  });

  test('backs up and restores versions', () async {
    await bandWithSong();
    await versions.adopt(title(), version('v1.rpp'), 'main');
    final id = version('v1.rpp').metadata!.id;
    Future<List<Backup>> backups() => container.read(
      historyProvider((title().id, version('v1.rpp').fileName)).future,
    );

    await versions.backup(title(), version('v1.rpp'));
    final saved = (await backups()).single;
    await versions.editVersion(
      title(),
      version('v1.rpp'),
      name: 'v1',
      label: 'changed',
    );

    await versions.restore(title(), version('v1.rpp'), saved);
    // The label is stored outside the project: a restore keeps it.
    expect(version('v1.rpp').metadata!.id, id);
    expect(version('v1.rpp').metadata!.label, 'changed');
    // The state before the restore is backed up first.
    expect(await backups(), hasLength(2));
  });
}
