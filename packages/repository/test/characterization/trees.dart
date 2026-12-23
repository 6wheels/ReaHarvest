// The two trees whose scan and fix plans are frozen by the dumps.

import 'dart:convert';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:reaharvest_rpp/reaharvest_rpp.dart';

import '../memory_storage.dart';
import '../title_scan_test.dart' show project;

/// A library on its storage, with the node files the tree holds.
typedef Tree = ({MemoryStorage storage, Library library});

/// Prefix of the ids written by the trees: the dumps keep them as they are.
const treeIdPrefix = '01TREE';

String _id(int n) => '$treeIdPrefix${'0' * 18}${n.toString().padLeft(2, '0')}';

final _leo = MemberId(_id(1));
final _first = VersionId(_id(2));
final _second = VersionId(_id(3));
final _gone = VersionId(_id(4));
final _copied = VersionId(_id(5));
final _mix = VersionId(_id(6));
final _kept = VersionId(_id(7));

/// Status labels of the library of the classic tree.
const statusLabels = {'mixing': 'Mixing'};

const _album = 'Band/Album';
const _corrupted = '<REAPER_PROJECT  <TRACK';

/// A `local` library: every case of the scan and of the planner.
Future<Tree> classicTree() async {
  final storage = MemoryStorage();
  _song(storage);
  _damaged(storage);
  _rough(storage);
  _mixed(storage);
  _duplicates(storage);
  _misplaced(storage);
  _outside(storage);
  await _classicNodes(storage);
  storage.log.clear();
  final library = Library(
    id: LibraryId(_id(8)),
    mode: LibraryMode.local,
    layout: Layout.classic(),
    knownValues: const [
      KnownValue('Band', [KnownValue('Album')]),
      KnownValue('Guest', [KnownValue('Single')]),
      KnownValue('Solo', [KnownValue('Set')]),
    ],
    members: [Member(_leo, 'Leo')],
  );
  return (storage: storage, library: library);
}

/// A `cloud` repository: its scan writes no node file.
Future<Tree> repositoryTree() async {
  final storage = MemoryStorage()
    ..put(
      '$_album/Song/Versions/v1/v1.rpp',
      project([r'Media\a.wav'], id: _first),
    )
    ..put('$_album/Song/Versions/v1/Media/a.wav', 'a')
    ..put('$_album/Draft/Versions/v1/v1.rpp', project([r'.\take.wav']))
    ..put('$_album/Draft/Versions/v1/take.wav', 'take')
    ..put('Other/Demo/Take/Versions/v1/v1.rpp', project([]));
  for (final (n, dir, level) in [
    (20, 'Band', 'artist'),
    (21, _album, 'album'),
    (22, '$_album/Song', 'title'),
  ]) {
    await writeNodeFile(storage, dir, NodeFile(NodeId(_id(n)), level));
  }
  storage.log.clear();
  final library = Library(
    id: LibraryId(_id(9)),
    mode: LibraryMode.cloud,
    layout: Layout.classic(),
  );
  return (storage: storage, library: library);
}

/// Copies, several projects, media to bring in, a subproject, an other file
/// and a leftover.
void _song(MemoryStorage storage) {
  const versions = '$_album/Song/Versions';
  const kick = r'..\..\Samples\kick.wav';
  final original = project([r'Media\a.wav', kick], id: _first);
  storage
    ..put('$versions/v1/v1.rpp', original)
    ..put('$versions/v1/v1 (2).rpp', project([r'Media\a.wav'], id: _first))
    ..put('$versions/v1/Media/a.wav', 'a')
    ..put('$versions/v1/Media/sub.rpp', project([]))
    ..put('$versions/v1/Media/sub.rpp-PROX', 'proxy')
    ..put('$versions/v1/Renders/master.wav', 'render')
    ..put('$versions/v1 (2)/v1.rpp', project([r'Media\a.wav'], id: _first))
    ..put('$versions/v1 (2)/Media/a.wav', 'a')
    ..put(
      '$versions/v2/v2.rpp',
      project(
        [r'Media\b.wav', r'..\v1\Media\sub.rpp', kick],
        record: 'audio',
        render: 'mix.wav',
        id: _second,
      ),
    )
    ..put('$versions/v2/alt.rpp', project([r'Media\b.wav']))
    ..put('$versions/v2/Media/b.wav', 'b')
    ..put('$_album/Song/Samples/kick.wav', 'kick')
    ..put('$_album/Song/notes.txt', 'notes')
    ..put('$_album/Song/stray.wav', 'stray');
}

/// A missing and an external media, a corrupted project; two media of the
/// same name.
void _damaged(MemoryStorage storage) {
  storage
    ..put(
      '$_album/Broken/Versions/v1/v1.rpp',
      project([r'Media\gone.wav', r'C:\Sounds\x.wav']),
    )
    ..put('$_album/Broken/Versions/bad/bad.rpp', _corrupted)
    ..put(
      '$_album/Clash/Versions/v1/v1.rpp',
      project([r'takes\a.wav', r'bounces\a.wav']),
    )
    ..put('$_album/Clash/Versions/v1/takes/a.wav', 'take')
    ..put('$_album/Clash/Versions/v1/bounces/a.wav', 'bounce');
}

/// Projects outside any version folder, in folders naming a member and a
/// status.
void _rough(MemoryStorage storage) {
  storage
    ..put('$_album/Rough/Leo/Mixing/idea.rpp', project([]))
    ..put('$_album/Rough/Leo/Mixing/idea.rpp-bak', 'backup')
    ..put('$_album/Rough/Old/idea.rpp', project([]));
}

/// A project with every field read from it, a plugin state naming a file,
/// a backup point and a trashed version.
void _mixed(MemoryStorage storage) {
  const title = '$_album/Mix';
  storage
    ..put('$title/Versions/v1/v1.rpp', _mixProject())
    ..put('$title/Versions/v1/Media/a.wav', 'a')
    ..put('$title/Versions/v1/.history/v1-point.rpp', project([]))
    ..put('$title/.trash/old/old.rpp', project([]))
    ..put('$title/sample.wav', 'sample');
}

String _mixProject() {
  final state = base64.encode(utf8.encode('sample.wav'));
  final text = [
    '<REAPER_PROJECT 0.1 "7.84/win64" 0',
    '  RECORD_PATH "Media" ""',
    r'  RENDER_FILE "Renders\mix.wav"',
    '  TEMPO 96 4 4',
    '  SAMPLERATE 48000 0 0',
    '  <TRACK',
    '    <FXCHAIN',
    '      <VST "VST: ReaSamplOmatic5000 (Cockos)" reasamplomatic.dll 0 ""',
    '        $state',
    '      >',
    '    >',
    '    <ITEM',
    '      POSITION 1.5',
    '      LENGTH 10',
    '      <SOURCE WAVE',
    r'        FILE "Media\a.wav"',
    '      >',
    '    >',
    '  >',
    '>',
  ].join('\n');
  return setExtState(
    text,
    VersionMetadata.section,
    VersionMetadata(id: _mix).toExtState(),
  );
}

/// A duplicated version id, a media outside every title, and a version known
/// by another title.
void _duplicates(MemoryStorage storage) {
  storage
    ..put(
      '$_album/One/Versions/v1/v1.rpp',
      project([r'..\..\..\..\shared.wav'], id: _copied),
    )
    ..put('$_album/Two/Versions/v1/v1.rpp', project([], id: _copied))
    ..put('Band/shared.wav', 'shared')
    ..put('$_album/Found/Versions/v1/v1.rpp', project([], id: _gone))
    ..put('$_album/Mute/Versions/v1/v1.rpp', project([], id: _kept))
    ..put('$_album/Mute/$nodeFileName', 'not json');
}

/// Titles at the wrong place for the layout and its known values.
void _misplaced(MemoryStorage storage) {
  for (final title in [
    'Album/Moved',
    'Album/One',
    'Band/Loose',
    'Stranger/Disc/Tune',
    'Solo/Set/Track',
  ]) {
    storage.put('$title/Versions/v1/v1.rpp', project([]));
  }
}

/// Projects above the title level and a file outside any title.
void _outside(MemoryStorage storage) {
  storage
    ..put('Guest/Single/demo.rpp', project([]))
    ..put('Guest/Single/bad.rpp', _corrupted)
    ..put('Guest/Single/cover.txt', 'cover')
    ..put('Band/readme.txt', 'readme');
}

Future<void> _classicNodes(MemoryStorage storage) async {
  final song = NodeFile(
    NodeId(_id(10)),
    'title',
    tags: const ['live'],
    versionStatuses: {_first: 'mixing', _gone: 'mixing'},
    versionLabels: {_first: 'v1', _gone: 'Old take'},
    versionOwners: {_first: _leo, _gone: _leo},
  );
  await writeNodeFile(storage, '$_album/Song', song);
  await writeNodeFile(
    storage,
    '$_album/Empty',
    NodeFile(NodeId(_id(11)), 'title'),
  );
  // A node of the title level where an album is expected.
  await writeNodeFile(storage, 'Solo/Set', NodeFile(NodeId(_id(12)), 'title'));
}
