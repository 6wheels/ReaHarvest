// Freezes what the fix plans hold today (SPEC §5.8 step 4). No plan is
// applied: every plan starts from the scanned tree.

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'dump.dart';
import 'trees.dart';

typedef _Planned = ({MigrationFix fix, MediaPlan plan});

typedef _Scanned = ({Tree tree, ScanResult result});

Future<_Scanned> _scanned(Tree tree) async => (
  tree: tree,
  result: await scan(
    tree.storage,
    tree.library,
    writeNodes: tree.library.mode == LibraryMode.local,
  ),
);

Future<List<_Planned>> _plan(
  _Scanned scanned,
  List<MigrationFix> fixes,
) async => [
  for (final fix in fixes)
    (
      fix: fix,
      plan: planFix(
        fix,
        await gatherFix(scanned.tree.storage, fix),
        usage: mediaUsage(scanned.result),
      ),
    ),
];

MigrationFix _proposed(
  _Scanned scanned,
  ScanCandidate candidate, {
  bool moveAncestors = true,
}) => proposeFix(
  candidate,
  scanned.tree.library,
  nodes: scanned.result.nodes,
  statusLabels: statusLabels,
  moveAncestors: moveAncestors,
);

List<MigrationFix> _allProposed(_Scanned scanned) => [
  for (final c in scanned.result.candidates) _proposed(scanned, c),
];

/// The fixes of the candidates moving an ancestor, without that move.
List<MigrationFix> _ancestorsKept(_Scanned scanned) => [
  for (final c in scanned.result.candidates)
    if (proposedMoves(c).any((move) => move.path != c.root))
      _proposed(scanned, c, moveAncestors: false),
];

/// The fixes [proposeFix] never gives, as the application builds them.
List<MigrationFix> _built(_Scanned scanned) {
  const song = 'Band/Album/Song';
  final library = scanned.tree.library;
  final candidate = scanned.result.candidates.singleWhere(
    (c) => c.root == song,
  );
  final version = _proposed(
    scanned,
    candidate,
  ).versions.singleWhere((v) => v.source == '$song/Versions/v2/v2.rpp');
  return [
    MoveProject(
      version,
      'Band/Album/Elsewhere',
      level: library.layout!.leaf.key,
      parentLevels: parentLevelKeys(library.layout!),
      sourceTitle: sourceTitleOf(candidate, library, scanned.result.nodes),
    ),
    const AttachFile('Band/readme.txt', song),
    const AttachFile('Band/shared.wav', song),
    const AttachFile('Guest/Single/cover.txt', song),
    _versionMedia(scanned.result, 'Band/Album/One'),
  ];
}

OrganizeVersionMedia _versionMedia(ScanResult result, String path) {
  final title = result.titles.singleWhere((t) => t.path == path);
  final version = title.versions.single;
  return OrganizeVersionMedia(
    FixVersion(
      joinPath(title.path, version.fileName),
      folder: version.folder!,
      label: version.metadata?.label ?? '',
    ),
  );
}

String _text(List<_Planned> planned) {
  final dump = Dump();
  for (final (:fix, :plan) in planned) {
    dumpPlan(dump, fix, plan);
  }
  return '$dump';
}

/// Every plan of the classic tree.
Future<List<MediaPlan>> _classicPlans() async {
  final scanned = await _scanned(await classicTree());
  final planned = await _plan(scanned, [
    ..._allProposed(scanned),
    ..._ancestorsKept(scanned),
    ..._built(scanned),
  ]);
  return [for (final p in planned) p.plan];
}

void main() {
  test('plans the proposed fixes of the classic tree as expected', () async {
    final scanned = await _scanned(await classicTree());

    final planned = await _plan(scanned, _allProposed(scanned));

    expectDump('plan_classic', _text(planned));
  });

  test('plans the proposed fixes of the repository tree as expected', () async {
    final scanned = await _scanned(await repositoryTree());

    final planned = await _plan(scanned, _allProposed(scanned));

    expectDump('plan_repository', _text(planned));
  });

  test('plans the fixes keeping the ancestors as expected', () async {
    final scanned = await _scanned(await classicTree());

    final planned = await _plan(scanned, _ancestorsKept(scanned));

    expectDump('plan_ancestors_kept', _text(planned));
  });

  test('plans the fixes never proposed as expected', () async {
    final scanned = await _scanned(await classicTree());

    final planned = await _plan(scanned, _built(scanned));

    expectDump('plan_built', _text(planned));
  });

  test('plans every operation type on the classic tree', () async {
    final plans = await _classicPlans();

    final types = {
      for (final plan in plans)
        for (final operation in plan.operations) operation.runtimeType,
    };
    expect(types, {
      MoveFile,
      CopyFile,
      CreateFolder,
      RemoveFolder,
      CreateTitle,
      CreateNode,
      SetVersionEntries,
      RewriteProject,
    });
  });

  test('plans every file role on the classic tree', () async {
    final plans = await _classicPlans();

    final roles = {
      for (final plan in plans)
        for (final operation in plan.operations)
          ?switch (operation) {
            MoveFile(:final role) || CopyFile(:final role) => role,
            _ => null,
          },
    };
    expect(roles, FileRole.values.toSet());
  });

  test('plans every report kind on the classic tree', () async {
    final plans = await _classicPlans();

    final kinds = {for (final plan in plans) ...plan.blocked.items.keys};
    expect(kinds, {
      ReportKind.fixFailed,
      ReportKind.missingMedia,
      ReportKind.externalMedia,
      ReportKind.referencedByPlugin,
      ReportKind.referencedByProject,
      ReportKind.projectUnreadable,
      ReportKind.targetExists,
      ReportKind.leftoversKept,
      ReportKind.fileRenamed,
      ReportKind.ownerFromFolder,
      ReportKind.statusFromFolder,
    });
  });
}
