// Freezes what the scan produces today (SPEC §5.8 step 3).

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import '../title_scan_test.dart' show expectAsFullScan;
import 'dump.dart';
import 'trees.dart';

/// The issue kinds the scan reports today.
const _kinds = {
  ReportKind.titleTooHigh,
  ReportKind.misplacedLevel,
  ReportKind.unknownValue,
  ReportKind.outsideLayout,
  ReportKind.projectTooShallow,
  ReportKind.knownVersionElsewhere,
  ReportKind.projectInTitleFolder,
  ReportKind.severalProjectsInVersion,
  ReportKind.duplicateVersionId,
  ReportKind.projectCopy,
  ReportKind.fileOutsideTitle,
  ReportKind.mediaOutsideVersion,
  ReportKind.missingMedia,
  ReportKind.externalMedia,
  ReportKind.recordPathNotMedia,
  ReportKind.renderFileForm,
  ReportKind.otherFile,
  ReportKind.leftover,
};

/// The fields of a scan dump.
const _fields = {
  'title.path',
  'title.id',
  'title.levels',
  'title.tags',
  'title.versions',
  'title.versionStatuses',
  'title.trashedVersions',
  'title.trashSize',
  'title.backups',
  'candidate.root',
  'candidate.title',
  'candidate.versions',
  'issue.kind',
  'issue.path',
  'issue.detail',
  'issue.level',
  'issue.target',
  'project.path',
  'project.folder',
  'project.date',
  'project.sizes',
  'project.versionId',
  'project.label',
  'project.owner',
  'project.tempo',
  'project.sampleRate',
  'project.length',
  'project.tracks',
  'project.items',
  'project.plugins',
  'project.recordPath',
  'project.renderFile',
  'references.path',
  'references.media',
  'references.namedFiles',
  'library.issues',
  'library.corrupted',
  'library.orphanNodes',
  'library.toAdopt',
  'nodeFile.path',
  'nodeFile.level',
  'nodeFile.id',
};

/// Scans [tree] and dumps the result with the node files it wrote.
Future<(ScanResult, Dump)> _scanned(Tree tree) async {
  final (:storage, :library) = tree;
  final result = await scan(
    storage,
    library,
    writeNodes: library.mode == LibraryMode.local,
  );
  final paths = [
    for (final line in storage.log)
      if (line.startsWith('write ') && line.endsWith('/$nodeFileName'))
        line.substring('write '.length),
  ]..sort();
  final written = [
    for (final path in paths)
      (path, (await readNodeFile(storage, parentOf(path)))!),
  ];
  final dump = Dump();
  dumpScan(dump, result, written);
  return (result, dump);
}

Future<void> _expectTitlesAsFullScan(Tree tree) async {
  final (:storage, :library) = tree;
  final (full, _) = await _scanned(tree);
  expect(full.titles, isNotEmpty);
  for (final title in full.titles) {
    final one = await scanTitle(storage, library, title, stored: full);
    expectAsFullScan(one, full, title.path);
  }
}

void main() {
  test('scans the classic tree as expected', () async {
    final (_, dump) = await _scanned(await classicTree());

    expectDump('scan_classic', '$dump');
  });

  test('scans the repository tree as expected', () async {
    final (_, dump) = await _scanned(await repositoryTree());

    expectDump('scan_repository', '$dump');
  });

  test('reports every issue kind on the classic tree', () async {
    final (result, _) = await _scanned(await classicTree());

    expect(result.issues.items.keys.toSet(), _kinds);
    expect(result.orphanNodes, isNotEmpty);
    expect(result.corrupted.where(isProjectFile), isNotEmpty);
    expect(result.corrupted.where((p) => p.endsWith(nodeFileName)), isNotEmpty);
    expect(result.toAdopt, isNotEmpty);
  });

  test('holds a value in every field on the classic tree', () async {
    final (_, dump) = await _scanned(await classicTree());

    expect(dump.fields, _fields);
  });

  test('writes node files and nothing else on the classic tree', () async {
    final tree = await classicTree();

    await _scanned(tree);

    expect(tree.storage.log, isNotEmpty);
    expect(tree.storage.log, everyElement(startsWith('write ')));
    expect(tree.storage.log, everyElement(endsWith('/$nodeFileName')));
  });

  test('writes nothing on the repository tree', () async {
    final tree = await repositoryTree();

    await _scanned(tree);

    expect(tree.storage.log, isEmpty);
  });

  test('scans each title of the classic tree as the full scan', () async {
    await _expectTitlesAsFullScan(await classicTree());
  });

  test('scans each title of the repository tree as the full scan', () async {
    await _expectTitlesAsFullScan(await repositoryTree());
  });
}
