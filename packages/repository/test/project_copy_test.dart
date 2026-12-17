import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:reaharvest_rpp/reaharvest_rpp.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

const _blank = '<REAPER_PROJECT 0.1 "7.84/win64" 0\n>';

String _project([VersionId? id]) => id == null
    ? _blank
    : setExtState(
        _blank,
        VersionMetadata.section,
        VersionMetadata(id: id).toExtState(),
      );

void main() {
  const song = 'band/album/song';
  late MemoryStorage storage;
  final id = VersionId.generate();

  Future<ScanResult> scanSong() => scan(
    storage,
    Library(
      id: LibraryId.generate(),
      mode: LibraryMode.local,
      layout: Layout.classic(),
    ),
  );

  List<ReportItem> copies(ScanResult r) =>
      r.issues.items[ReportKind.projectCopy] ?? const [];

  setUp(() {
    storage = MemoryStorage()
      ..put(
        '$song/Versions/v1/v1.RPP',
        _project(id),
        modified: DateTime(2026, 1, 2),
      );
  });

  group('copyOriginalName', () {
    test('matches the generic patterns, whatever the provider', () {
      expect(copyOriginalName('x (1)'), 'x');
      expect(copyOriginalName('my song (12)'), 'my song');
      expect(copyOriginalName("x (Bob's conflicted copy 2026-01-01)"), 'x');
      expect(copyOriginalName('x (conflicted copy 2026-01-01)'), 'x');
      expect(copyOriginalName('x (CONFLICTED COPY)'), 'x');
      expect(copyOriginalName('x.sync-conflict-20260101-1200-ABC'), 'x');
    });

    test('does not match other names', () {
      for (final name in ['x', 'x (a)', 'x(1)', '(1)', 'x copy', 'x-PC']) {
        expect(copyOriginalName(name), isNull, reason: name);
      }
    });
  });

  group('project copies', () {
    for (final name in [
      'v1 (1).RPP',
      'v1 (2).rpp',
      "v1 (Bob's conflicted copy 2026-01-01).RPP",
      'v1 (conflicted copy 2026).rpp',
      'v1.sync-conflict-20260101-1200-ABC.RPP',
    ]) {
      test('$name holding the same id is a copy, not a version', () async {
        storage.put('$song/Versions/v1/$name', _project(id));
        final result = await scanSong();

        expect(copies(result).map((i) => i.path), ['$song/Versions/v1/$name']);
        final copy = storage.files['$song/Versions/v1/$name']!;
        expect(
          copies(result).single.detail,
          '${'v1.RPP'}\n'
          '${DateTime(2026, 1, 2).toIso8601String()} '
          '${storage.files['$song/Versions/v1/v1.RPP']!.bytes.length} B\n'
          '${copy.modified.toIso8601String()} '
          '${copy.bytes.length} B',
        );
        expect(
          result.issues.items,
          isNot(contains(ReportKind.duplicateVersionId)),
        );
        expect(
          result.issues.items,
          isNot(contains(ReportKind.severalProjectsInVersion)),
        );
        expect(result.titles.single.versions.map((v) => v.fileName), [
          'Versions/v1/v1.RPP',
        ]);
        expect(result.candidates.single.versions.map((v) => v.fileName), [
          'Versions/v1/v1.RPP',
        ]);
        expect(result.toAdopt, isEmpty);
      });
    }

    test('without id is a copy and is not adopted', () async {
      storage.put('$song/Versions/v1/v1 (1).RPP', _project());
      final result = await scanSong();

      expect(copies(result), hasLength(1));
      expect(result.toAdopt, isEmpty);
    });

    test('with another id is not a copy', () async {
      storage.put(
        '$song/Versions/v1/v1 (1).RPP',
        _project(VersionId.generate()),
      );
      final result = await scanSong();

      expect(copies(result), isEmpty);
      expect(
        result.issues.items,
        contains(ReportKind.severalProjectsInVersion),
      );
      expect(result.titles.single.versions, hasLength(2));
    });

    test('without its original is not a copy', () async {
      storage.put('$song/Versions/v2/v2 (1).RPP', _project(id));
      final result = await scanSong();

      expect(copies(result), isEmpty);
      expect(result.titles.single.versions, hasLength(2));
    });

    test('is reported on the candidate of its title', () async {
      storage.put('$song/Versions/v1/v1 (1).RPP', _project(id));
      final result = await scanSong();

      expect(result.candidates.single.issues.items[ReportKind.projectCopy], [
        copies(result).single,
      ]);
    });
  });

  group('version folder copies', () {
    for (final name in [
      'v1 (1)',
      "v1 (Bob's conflicted copy 2026-01-01)",
      'v1 (conflicted copy 2026)',
      'v1.sync-conflict-20260101-1200-ABC',
    ]) {
      test('$name holding the same id stays a version, reported', () async {
        storage.put('$song/Versions/$name/v1.RPP', _project(id));
        final result = await scanSong();

        expect(copies(result).map((i) => i.path), ['$song/Versions/$name']);
        expect(copies(result).single.detail, startsWith('v1\n'));
        expect(
          result.issues.items,
          isNot(contains(ReportKind.duplicateVersionId)),
        );
        expect(result.titles.single.versions.map((v) => v.folder), [
          name,
          'v1',
        ]);
        expect(result.candidates.single.versions.map((v) => v.folder), ['v1']);
      });
    }

    test('without id is a copy, never in the candidate versions', () async {
      storage.put('$song/Versions/v1 (1)/v1.RPP', _project());
      final result = await scanSong();

      expect(copies(result).map((i) => i.path), ['$song/Versions/v1 (1)']);
      expect(result.candidates.single.versions.map((v) => v.folder), ['v1']);
    });

    test('with another id is not a copy (folder named by an attach)', () async {
      storage.put(
        '$song/Versions/v1 (2)/v1.RPP',
        _project(VersionId.generate()),
      );
      final result = await scanSong();

      expect(copies(result), isEmpty);
      expect(result.titles.single.versions, hasLength(2));
    });

    test('without its original folder is not a copy', () async {
      storage.put('$song/Versions/v3 (1)/v3.RPP', _project(id));
      final result = await scanSong();

      expect(copies(result), isEmpty);
      expect(result.issues.items, contains(ReportKind.duplicateVersionId));
    });
  });

  group('candidates that are no title', () {
    const stray = 'band/album/other';

    test('project copy is reported and left out of the versions', () async {
      storage
        ..put('$stray/Versions/v1/v1.RPP', _project(id))
        ..put('$stray/Versions/v1/v1 (1).RPP', _project(id));
      // No node file: a folder that is no title yet.
      final result = await scan(
        storage,
        Library(
          id: LibraryId.generate(),
          mode: LibraryMode.cloud,
          layout: Layout.classic(),
        ),
        writeNodes: false,
      );

      final candidate = result.candidates.singleWhere((c) => c.root == stray);
      expect(candidate.title, isNull);
      expect(
        candidate.issues.items[ReportKind.projectCopy]?.map((i) => i.path),
        ['$stray/Versions/v1/v1 (1).RPP'],
      );
      expect(candidate.versions.map((v) => v.fileName), ['Versions/v1/v1.RPP']);
      expect(
        result.issues.items,
        isNot(contains(ReportKind.severalProjectsInVersion)),
      );
    });

    test('version folder copy is reported and left out', () async {
      storage
        ..put('$stray/Versions/v1/v1.RPP', _project(id))
        ..put('$stray/Versions/v1 (1)/v1.RPP', _project());
      // No node file: a folder that is no title yet.
      final result = await scan(
        storage,
        Library(
          id: LibraryId.generate(),
          mode: LibraryMode.cloud,
          layout: Layout.classic(),
        ),
        writeNodes: false,
      );

      final candidate = result.candidates.singleWhere((c) => c.root == stray);
      expect(
        candidate.issues.items[ReportKind.projectCopy]?.map((i) => i.path),
        ['$stray/Versions/v1 (1)'],
      );
      expect(candidate.versions.map((v) => v.fileName), ['Versions/v1/v1.RPP']);
    });
  });

  test('the main project of a copied folder is the first by name', () async {
    storage
      ..put('$song/Versions/v1 (1)/b.RPP', _project(VersionId.generate()))
      ..put('$song/Versions/v1 (1)/a.RPP', _project(id));
    final result = await scanSong();

    // a.RPP (same id as v1) decides, whatever the listing order.
    expect(copies(result).map((i) => i.path), ['$song/Versions/v1 (1)']);
    expect(copies(result).single.detail, startsWith('v1'));
  });
}
