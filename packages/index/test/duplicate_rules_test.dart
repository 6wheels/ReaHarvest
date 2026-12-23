// Pins the output of the three rules that find the versions sharing a version
// id (SPEC §4.2, manual duplication). The scanner's rule is the reference;
// the two others are copies that #364 removes. Where a copy diverges from the
// scanner, the expected value says so.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

// One version id per case.
const _twoTitles = VersionId('two-titles');
const _folderCopy = VersionId('folder-copy');
const _aboveTitle = VersionId('above-title');
const _knownByNode = VersionId('known-by-node');
const _looseInTitle = VersionId('loose-in-title');
const _twoRoots = VersionId('two-roots');
const _twoLibraries = VersionId('two-libraries');

const _main = LibraryId('main');
const _second = LibraryId('second');

const _dupA = 'band/album/dup-a/Versions/v1/v1.rpp';
const _dupB = 'band/album/dup-b/Versions/v1/v1.rpp';
const _original = 'band/album/copied/Versions/v1/v1.rpp';
const _copyFolder = 'band/album/copied/Versions/v1 (1)';
const _copy = '$_copyFolder/v1.rpp';
const _held = 'band/album/held/Versions/v1/v1.rpp';
const _above = 'band/above.rpp';
const _moved = 'band/moved.rpp';
const _former = 'band/album/former';
const _looseVersion = 'band/album/loose/Versions/v1/v1.rpp';
const _loose = 'band/album/loose/loose.rpp';
const _shared = 'band/album/shared/Versions/v1/v1.rpp';
const _twin = 'band/album/twin/Versions/v1/v1.rpp';

const _workspaceFiles = {
  _dupA: _twoTitles,
  _dupB: _twoTitles,
  _original: _folderCopy,
  _copy: _folderCopy,
  _held: _aboveTitle,
  _above: _aboveTitle,
  _moved: _knownByNode,
  // The title of [_moved] before it was moved keeps another version.
  '$_former/Versions/v2/v2.rpp': VersionId('other'),
  _looseVersion: _looseInTitle,
  _loose: _looseInTitle,
  _shared: _twoRoots,
  _twin: _twoLibraries,
};

/// The scan of each root, and the index holding them.
typedef _Scans = ({
  ScanResult workspace,
  ScanResult repository,
  ScanResult second,
  LocalIndex index,
});

Library _library(LibraryId id, LibraryMode mode) =>
    Library(id: id, mode: mode, layout: Layout.classic());

/// A storage on a new folder of [temp] holding one project per entry of
/// [files].
MountedFolderStorage _root(
  Directory temp,
  String name,
  Map<String, VersionId> files,
) {
  final root = p.join(temp.path, name);
  for (final MapEntry(key: path, value: id) in files.entries) {
    File(p.joinAll([root, ...path.split('/')]))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(
        [
          '<REAPER_PROJECT 0.1 "7.84/win64" 0',
          '  <EXTSTATE',
          '    <${VersionMetadata.section}',
          '      ${VersionMetadata.idKey} $id',
          '    >',
          '  >',
          '>',
        ].join('\n'),
      );
  }
  return MountedFolderStorage(root);
}

/// Scans the three roots, indexes them, then scans again the title [_former]
/// of the workspace alone, so that the index runs its own rule.
Future<_Scans> _scanAll(Directory temp) async {
  final main = _library(_main, LibraryMode.cloud);
  final second = _library(_second, LibraryMode.local);
  final workspace = _root(temp, 'workspace', _workspaceFiles);
  final repository = _root(temp, 'repository', {_shared: _twoRoots});
  final other = _root(temp, 'second', {_twin: _twoLibraries});
  // The first scan creates the node files.
  await scan(workspace, main);
  await setVersionStatus(workspace, _former, _knownByNode, 'done');
  await scan(repository, main);

  final scans = (
    workspace: await scan(workspace, main),
    repository: await scan(repository, main, writeNodes: false),
    second: await scan(other, second),
    index: LocalIndex.inMemory(),
  );
  final index = scans.index
    ..update(main, scans.workspace)
    ..update(main, scans.repository, source: RootKind.repository)
    ..update(second, scans.second);
  final stored = index.storedTitle(_main, _former)!;
  final title = await scanTitle(
    workspace,
    main,
    stored.titles.single,
    stored: stored,
  );
  index.updateTitle(main, _former, title);
  return scans;
}

/// The duplicated version ids of a scan: path and id.
List<(String, String?)> _duplicates(ScanResult scan) => [
  for (final i in scan.issues.items[ReportKind.duplicateVersionId] ?? const [])
    (i.path, i.detail),
];

/// The versions known by another title of a scan: path and target.
List<(String, String?)> _knownElsewhere(ScanResult scan) => [
  for (final i
      in scan.issues.items[ReportKind.knownVersionElsewhere] ?? const [])
    (i.path, i.target),
];

void main() {
  late Directory temp;
  late _Scans scans;

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('reaharvest_duplicates_');
    scans = await _scanAll(temp);
  });
  tearDown(() {
    scans.index.close();
    temp.deleteSync(recursive: true);
  });

  test('the scan reports the ids shared by versions of titles, per root', () {
    // Sorted by path.
    expect(_duplicates(scans.workspace), [
      (_dupA, _twoTitles),
      (_dupB, _twoTitles),
    ]);
    expect(_duplicates(scans.repository), isEmpty);
    expect(_duplicates(scans.second), isEmpty);

    expect(_knownElsewhere(scans.workspace), [(_moved, _former)]);
    expect(_knownElsewhere(scans.repository), isEmpty);
    expect(_knownElsewhere(scans.second), isEmpty);

    // Why the copied version folder is no duplicate.
    expect(
      scans.workspace.issues.items[ReportKind.projectCopy]!.map((i) => i.path),
      [_copyFolder],
    );
  });

  test('the index reports more duplicates after updateTitle', () {
    final duplicates = [
      for (final i in scans.index.issues(kind: ReportKind.duplicateVersionId))
        (i.library, i.source, i.item.path, i.item.detail),
    ];
    const ws = RootKind.workspace;
    expect(
      duplicates,
      unorderedEquals([
        (_main, ws, _dupA, _twoTitles),
        (_main, ws, _dupB, _twoTitles),
        // Divergence, removed by #364: a project above the title level is
        // not a version, the scanner reports nothing.
        (_main, ws, _held, _aboveTitle),
        (_main, ws, _above, _aboveTitle),
        // Divergence, removed by #364: nor is a project outside any version
        // folder of its title.
        (_main, ws, _looseVersion, _looseInTitle),
        (_main, ws, _loose, _looseInTitle),
      ]),
    );
    // Kept from the full scan: updateTitle does not compute it.
    expect(
      [
        for (final i in scans.index.issues(
          kind: ReportKind.knownVersionElsewhere,
        ))
          (i.library, i.source, i.item.path, i.item.target),
      ],
      [(_main, ws, _moved, _former)],
    );
    expect(
      scans.index
          .issues(kind: ReportKind.projectCopy)
          .map((i) => (i.library, i.source, i.item.path)),
      [(_main, ws, _copyFolder)],
    );
  });

  test('duplicateVersions pairs more versions than the scan', () {
    final duplicates = duplicateVersions(scans.index.titles());
    const ws = 'workspace';
    expect(
      {
        for (final MapEntry(key: id, value: versions) in duplicates.entries)
          id: [
            for (final (title, version) in versions)
              (
                title.libraryId,
                title.source.name,
                '${title.path}/${version.fileName}',
              ),
          ],
      },
      {
        _twoTitles: unorderedEquals([(_main, ws, _dupA), (_main, ws, _dupB)]),
        // Divergence, removed by #364: the scanner leaves conflict copies
        // out.
        _folderCopy: unorderedEquals([
          (_main, ws, _original),
          (_main, ws, _copy),
        ]),
        // Divergence, removed by #364: the scanner compares per root.
        _twoRoots: unorderedEquals([
          (_main, ws, _shared),
          (_main, 'repository', _shared),
        ]),
        // Divergence, removed by #364: the scanner compares per library.
        _twoLibraries: unorderedEquals([
          (_main, ws, _twin),
          (_second, ws, _twin),
        ]),
      },
    );
  });
}
