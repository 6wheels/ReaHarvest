import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

const _lib = LibraryId('L1');
const _alice = Member(MemberId('alice'), 'Alice');
const _goyo = Member(MemberId('goyo'), 'Goyo');
const _statuses = {
  'idea': 'Idea',
  'writing': 'Writing',
  'recording': 'Recording',
  'mixing': 'Mixing',
  'done': 'Done',
};

Library _library({List<Member> members = const []}) => Library(
  id: _lib,
  mode: LibraryMode.local,
  layout: Layout.classic(),
  knownValues: const [
    KnownValue('Artist', [KnownValue('Album')]),
  ],
  members: members,
);

const _project = '<REAPER_PROJECT 0.1 "7.0" 0\n  RECORD_PATH "Media" ""\n>\n';

void main() {
  group('proposeStatus', () {
    test('matches a key or a label, ignoring case, nothing fuzzy', () {
      expect(proposeStatus(_statuses, 'MIXING'), 'mixing');
      expect(proposeStatus(_statuses, 'Done'), 'done');
      expect(proposeStatus({'writing': 'Écriture'}, 'écriture'), 'writing');
      expect(proposeStatus({'Writing': 'x'}, 'writing'), 'Writing');
      expect(proposeStatus(_statuses, 'Mix'), isNull);
      expect(proposeStatus(_statuses, 'rec'), isNull);
      expect(proposeStatus(_statuses, 'demo'), isNull);
    });
  });

  group('proposeFix', () {
    late MemoryStorage storage;

    setUp(() => storage = MemoryStorage());

    /// Scans the library and proposes the fix of the candidate [root].
    Future<MigrationFix> propose(String root, {Library? library}) async {
      final lib = library ?? _library();
      final result = await scan(storage, lib);
      final candidate = result.candidates.firstWhere((c) => c.root == root);
      return proposeFix(
        candidate,
        lib,
        nodes: result.nodes,
        statusLabels: _statuses,
      );
    }

    String describe(MigrationFix fix) => '$fix';

    test('organizes a title in place, one version per project', () async {
      storage
        ..put('Artist/Album/Song/a.rpp', _project)
        ..put('Artist/Album/Song/v1/take 1.rpp', _project);

      final fix = await propose('Artist/Album/Song');

      expect(fix, isA<OrganizeTitle>());
      expect((fix as OrganizeTitle).titleFolder, isTrue);
      expect(describe(fix), '''
organizeTitle Artist/Album/Song -> Artist/Album/Song
  Artist/Album/Song/a.rpp -> a, a
  Artist/Album/Song/v1/take 1.rpp -> take 1, take 1''');
      expect(fix.level, 'title');
    });

    test('owner and status from the names of the folders, at any level, '
        'the first match each', () async {
      const song = 'Artist/Album/Song';
      storage
        ..put('$song/Alice/mixing/a.rpp', _project)
        ..put('$song/done/b.rpp', _project)
        ..put('$song/Drafting/ALICE/v1/c.rpp', _project)
        ..put('$song/Recording/Mixing/Bob/alice/d.rpp', _project)
        ..put('$song/Versions/Alice/Done/e.rpp', _project)
        ..put('$song/Misc/Goy/Mix/f.rpp', _project);

      final fix = await propose(
        song,
        library: _library(members: [_alice, _goyo]),
      );

      expect(
        [
          for (final v in fix.versions)
            [v.owner?.value, v.ownerFolder, v.status, v.statusFolder],
        ],
        [
          ['alice', '$song/Alice', 'mixing', '$song/Alice/mixing'],
          ['alice', '$song/Drafting/ALICE', null, null],
          // No fuzzy match: nothing proposed.
          [null, null, null, null],
          [
            'alice',
            '$song/Recording/Mixing/Bob/alice',
            'recording',
            '$song/Recording',
          ],
          // The folders below `Versions/` too, `Versions` itself aside.
          [
            'alice',
            '$song/Versions/Alice',
            'done',
            '$song/Versions/Alice/Done',
          ],
          [null, null, 'done', '$song/done'],
        ],
      );
      // The label stays the file name.
      expect(fix.versions.map((v) => v.label), ['a', 'c', 'f', 'd', 'e', 'b']);
    });

    test('a version known keeps its owner and status first', () async {
      const id = '01JKNOWNVERSION0000000002';
      const song = 'Artist/Album/Song';
      storage
        ..put(
          '$song/Goyo/mixing/v.rpp',
          _project.replaceFirst(
            '>\n',
            '  <EXTSTATE\n    <REAHARVEST\n      VERSIONID $id\n'
                '    >\n  >\n>\n',
          ),
        )
        ..put(
          '$song/.node.json',
          '{"nodeId":"${newUlid()}","level":"title",'
              '"versionOwners":{"$id":"alice"},'
              '"versionStatuses":{"$id":"done"}}',
        );

      final fix = await propose(
        song,
        library: _library(members: [_alice, _goyo]),
      );

      final v = fix.versions.single;
      expect(
        [v.owner, v.ownerFolder, v.status, v.statusFolder],
        [_alice.id, null, 'done', null],
      );
    });

    test('no owner when the library declares no members', () async {
      storage.put('Artist/Album/Song/Alice/a.rpp', _project);

      final fix = await propose('Artist/Album/Song');

      expect(fix.versions.single.owner, isNull);
    });

    test('label, owner and status of an adopted version', () async {
      const id = '01JKNOWNVERSION0000000000';
      storage.put(
        'Artist/Album/Song/v/v.rpp',
        _project.replaceFirst(
          '>\n',
          '  <EXTSTATE\n    <REAHARVEST\n      VERSIONID $id\n    >\n  >\n>\n',
        ),
      );
      storage.put(
        'Artist/Album/Song/.node.json',
        '{"nodeId":"${newUlid()}","level":"title",'
            '"versionLabels":{"$id":"Chorus B"},'
            '"versionOwners":{"$id":"alice"},'
            '"versionStatuses":{"$id":"done"}}',
      );
      storage.put('Artist/Album/Song/v/other.rpp', _project);

      final fix = await propose(
        'Artist/Album/Song',
        library: _library(members: [_alice]),
      );

      final adopted = fix.versions.firstWhere(
        (v) => v.source.endsWith('/v.rpp'),
      );
      expect(adopted.label, 'Chorus B');
      expect(adopted.folder, 'Chorus B');
      expect(adopted.owner, _alice.id);
      expect(adopted.status, 'done');
    });

    test('a label that cannot name a folder: made valid', () async {
      const id = '01JKNOWNVERSION0000000001';
      storage
        ..put(
          'Artist/Album/Song/v.rpp',
          _project.replaceFirst(
            '>\n',
            '  <EXTSTATE\n    <REAHARVEST\n      VERSIONID $id\n'
                '    >\n  >\n>\n',
          ),
        )
        ..put(
          'Artist/Album/Song/.node.json',
          '{"nodeId":"${newUlid()}","level":"title",'
              '"versionLabels":{"$id":"A/B"}}',
        );

      final fix = await propose('Artist/Album/Song');

      expect(fix.versions.single.label, 'A/B');
      expect(fix.versions.single.folder, 'A_B');
    });

    test('a file name that needs trimming: the folder is trimmed', () async {
      storage.put('Artist/Album/Song/take..rpp', _project);

      final fix = await propose('Artist/Album/Song');

      expect(fix.versions.single.label, 'take.');
      expect(fix.versions.single.folder, 'take');
    });

    test('nothing valid left: the file name, then a default', () async {
      const id = '01JKNOWNVERSION0000000002';
      storage
        ..put(
          'Artist/Album/Song/v.rpp',
          _project.replaceFirst(
            '>\n',
            '  <EXTSTATE\n    <REAHARVEST\n      VERSIONID $id\n'
                '    >\n  >\n>\n',
          ),
        )
        ..put(
          'Artist/Album/Song/.node.json',
          '{"nodeId":"${newUlid()}","level":"title",'
              '"versionLabels":{"$id":".."}}',
        );

      final fix = await propose('Artist/Album/Song');

      expect(fix.versions.single.folder, 'v');
      expect(folderForLabel('..'), isEmpty);
      expect(folderForLabel(' . '), isEmpty);
    });

    test('label and file name both empty once made valid: Version', () async {
      storage.put('Artist/Album/Song/...rpp', _project);

      final fix = await propose('Artist/Album/Song');

      expect(fix.versions.single.label, '..');
      expect(fix.versions.single.folder, 'Version');
    });

    test('the folder is made valid from a label, as the plan names it', () {
      expect(folderForLabel('Mix: v2?'), 'Mix_ v2_');
      expect(folderForLabel('  .a/b\\c. '), 'a_b_c');
      expect(folderForLabel('v1'), 'v1');
      expect(isValidFolderName(folderForLabel('<>|*"')), isTrue);
    });

    test('the owner name is proposed with the owner', () async {
      storage.put('Artist/Album/Song/Alice/a.rpp', _project);

      final fix = await propose(
        'Artist/Album/Song',
        library: _library(members: [_alice]),
      );

      expect(fix.versions.single.owner, _alice.id);
      expect(fix.versions.single.ownerName, 'Alice');
      final none = await propose('Artist/Album/Song');
      expect(none.versions.single.ownerName, isNull);
    });

    test('a title placed too high goes to its target', () async {
      storage.put('Artist/Lonely/v1/v1.rpp', _project);

      final fix = await propose('Artist/Lonely');

      expect(fix.target, 'Artist/_Unassigned/Lonely');
    });

    test('a folder at the wrong level takes its titles along', () async {
      storage.put('Album/Song/v1/v1.rpp', _project);

      final fix = await propose('Album/Song');

      expect(fix.target, 'Artist/Album/Song');
    });

    test('projects above the title level make a new title', () async {
      storage.put('Artist/song.rpp', _project);

      final fix = await propose('Artist');

      expect(fix, isA<OrganizeTitle>());
      expect((fix as OrganizeTitle).titleFolder, isFalse);
      expect(fix.target, 'Artist/_Unassigned/song');
    });

    test('projects at the library root make a new title', () async {
      storage.put('song.rpp', _project);

      final fix = await propose('');

      expect(fix.target, '_Unassigned/_Unassigned/song');
    });

    test('a candidate matched to a title is attached to it', () async {
      const id = '01JKNOWNVERSION0000000002';
      storage
        ..put(
          'Artist/Album/Song/.node.json',
          '{"nodeId":"${newUlid()}","level":"title",'
              '"versionLabels":{"$id":"Moved"}}',
        )
        ..put('Artist/Album/Song/v1/v1.rpp', _project)
        ..put(
          'Artist/Album/Copy/v/v.rpp',
          _project.replaceFirst(
            '>\n',
            '  <EXTSTATE\n    <REAHARVEST\n      VERSIONID $id\n'
                '    >\n  >\n>\n',
          ),
        );

      final fix = await propose('Artist/Album/Copy');

      expect(fix, isA<AttachVersions>());
      expect(fix.target, 'Artist/Album/Song');
      // The label the title knows it by, not its file name.
      expect(fix.versions.single.label, 'Moved');
    });

    test('the moves of a title and of its ancestors are composed', () {
      final layout = Layout.classic();
      final candidate = ScanCandidate(
        root: 'Jazz/Song',
        versions: [
          Version(fileName: 'v.rpp', modified: DateTime(2020), size: 0),
        ],
        issues: Report({
          ReportKind.titleTooHigh: [
            ReportItem.misplaced(
              'Jazz/Song',
              level: layout.leaf,
              target: 'Jazz/_Unassigned/Song',
            ),
          ],
          ReportKind.misplacedLevel: [
            ReportItem.misplaced(
              'Jazz',
              level: layout.levels.first,
              target: 'Rock',
            ),
          ],
        }),
      );
      final fix = proposeFix(candidate, _library());

      expect(fix.target, 'Rock/_Unassigned/Song');
      expect(
        [for (final m in proposedMoves(candidate)) '${m.path} -> ${m.target}'],
        ['Jazz/Song -> Jazz/_Unassigned/Song', 'Jazz -> Rock'],
      );
      // The move of the ancestor left out.
      expect(
        proposeFix(candidate, _library(), moveAncestors: false).target,
        'Jazz/_Unassigned/Song',
      );
    });

    test('a candidate above the title level has no move to compose', () {
      final candidate = ScanCandidate(
        root: 'Artist',
        versions: [
          Version(fileName: 'song.rpp', modified: DateTime(2020), size: 0),
        ],
        issues: Report({
          ReportKind.projectTooShallow: [
            ReportItem.misplaced(
              'Artist/song.rpp',
              level: Layout.classic().leaf,
            ),
          ],
        }),
      );
      expect(proposedMoves(candidate), isEmpty);
    });
  });

  group('levelSuggestions', () {
    Title title(String path, {LibraryId library = _lib}) => Title(
      id: NodeId(path),
      libraryId: library,
      path: path,
      levels: const {},
    );

    test('known values and the folders of the indexed titles', () {
      final titles = [
        title('Artist/Album/Song'),
        title('artist/Live/Tune'),
        title('Other/Album/Song'),
        // Placed too high, or of another library: left out.
        title('Artist/Lonely'),
        title('Artist/Elsewhere/Song', library: const LibraryId('L2')),
      ];
      final library = _library();

      expect(levelSuggestions(library, titles, const []), ['Artist', 'Other']);
      expect(levelSuggestions(library, titles, const ['ARTIST']), [
        'Album',
        'Live',
      ]);
      expect(levelSuggestions(library, titles, const ['Artist', 'Album']), [
        'Song',
      ]);
      expect(levelSuggestions(library, titles, const ['Nobody']), isEmpty);
      // An empty intermediate level is the unassigned folder.
      expect(
        levelSuggestions(
          library,
          [title('Artist/_Unassigned/Tune')],
          const ['Artist', ''],
        ),
        ['Tune'],
      );
      // No level below the title.
      expect(
        levelSuggestions(library, titles, const ['Artist', 'Album', 'Song']),
        isEmpty,
      );
    });

    test('nothing for a free tree', () {
      final free = Library(id: _lib, mode: LibraryMode.local, layout: null);
      expect(levelSuggestions(free, [title('a/b')], const []), isEmpty);
    });
  });

  group('layoutTarget', () {
    final layout = Layout.classic();

    test('joins the values, a missing level unassigned', () {
      expect(
        layoutTarget(layout, const [' Artist ', 'Album', 'Song']),
        'Artist/Album/Song',
      );
      expect(
        layoutTarget(layout, const ['Artist', '', 'Song']),
        'Artist/_Unassigned/Song',
      );
    });

    test('refuses a missing title or a value that cannot name a folder', () {
      for (final values in const [
        ['Artist', 'Album', ''],
        ['Artist', 'A/B', 'Song'],
        ['Artist', 'Assets', 'Song'],
        ['Artist', 'versions', 'Song'],
        ['Artist', 'Song'],
      ]) {
        expect(layoutTarget(layout, values), isNull, reason: '$values');
      }
    });
  });
}
