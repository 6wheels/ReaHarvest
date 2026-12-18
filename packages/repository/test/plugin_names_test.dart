import 'dart:convert';
import 'dart:io';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

import 'memory_storage.dart';

const song = 'Band/Album/Song';

List<int> utf16le(String text) => [
  for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
];

/// Base64 lines of a plugin state holding [state].
List<String> lines(List<int> state) {
  final text = base64.encode(state);
  return [
    for (var i = 0; i < text.length; i += 64)
      text.substring(i, i + 64 > text.length ? text.length : i + 64),
  ];
}

/// Project with a sampler whose state is [state], and the media [media].
String project(List<int> state, {List<String> media = const []}) => [
  '<REAPER_PROJECT 0.1 "7.0" 0',
  '  RECORD_PATH "Media" ""',
  '  <TRACK',
  for (final m in media) ...[
    '    <ITEM',
    '      <SOURCE WAVE',
    '        FILE "$m"',
    '      >',
    '    >',
  ],
  '    <FXCHAIN',
  '      <VST "VST: Sampler" sampler.dll 0 "" 1 ""',
  for (final line in lines(state)) '        $line',
  '      >',
  '    >',
  '  >',
  '>',
  '',
].join('\n');

void main() {
  group('attaching a file a project uses', () {
    late MemoryStorage storage;

    setUp(() {
      storage = MemoryStorage()
        ..put('$song/.node.json', '{}')
        ..put('Band/hat.wav', 'hat');
    });

    Future<MediaPlan> attach({
      Map<String, List<String>> usage = const {},
    }) async {
      const fix = AttachFile('Band/hat.wav', song);
      return planFix(fix, await gatherFix(storage, fix), usage: usage);
    }

    test('is moved when no project uses it', () async {
      storage.put('Band/other.rpp', project(utf16le('nothing')));

      final plan = await attach();

      expect(plan.blocked.isEmpty, isTrue);
      expect(plan.operations, isNotEmpty);
    });

    test('is kept when a project names it in a plugin state', () async {
      storage.put('Band/tracks.rpp', project(utf16le(r'D:\kits\Hat.wav')));

      final plan = await attach();

      expect(plan.operations, isEmpty);
      expect(plan.blocked.items[ReportKind.referencedByPlugin], [
        const ReportItem('Band/hat.wav', 'Band/tracks.rpp'),
      ]);
    });

    test('is kept when a project references it', () async {
      final plan = await attach(
        usage: {
          'Band/hat.wav': ['Band/Album/Song/v1/v1.rpp'],
        },
      );

      expect(plan.operations, isEmpty);
      // An ordinary FILE line, not a plugin state.
      expect(plan.blocked.items.keys, [ReportKind.referencedByProject]);
      expect(plan.blocked.items[ReportKind.referencedByProject], [
        const ReportItem('Band/hat.wav', 'Band/Album/Song/v1/v1.rpp'),
      ]);
    });

    test('is kept when a project beside it cannot be read', () async {
      storage.put('Band/bad.rpp', r'<REAPER_PROJECT  <TRACK');

      final plan = await attach();

      expect(plan.operations, isEmpty);
      expect(plan.blocked.items[ReportKind.projectUnreadable], hasLength(1));
    });

    test('is kept when a project of a parent folder cannot be read', () async {
      // The usual layout: the recordings lie in a subfolder of the project.
      storage
        ..put('loose/bad.rpp', r'<REAPER_PROJECT  <TRACK')
        ..put('loose/Audio/kick.wav', 'kick');
      const fix = AttachFile('loose/Audio/kick.wav', song);

      final plan = planFix(fix, await gatherFix(storage, fix));

      expect(plan.operations, isEmpty);
      expect(plan.blocked.items[ReportKind.projectUnreadable], [
        const ReportItem('loose/Audio/kick.wav', 'loose/bad.rpp'),
      ]);
    });

    test('is kept when a project cannot be opened at all', () async {
      storage
        ..put('Band/locked.rpp', 'x')
        ..locked.add('Band/locked.rpp');
      const fix = AttachFile('Band/hat.wav', song);

      final plan = planFix(fix, await gatherFix(storage, fix));

      expect(plan.operations, isEmpty);
      expect(plan.blocked.items[ReportKind.projectUnreadable], [
        const ReportItem('Band/hat.wav', 'Band/locked.rpp'),
      ]);
    });

    test('reports each unreadable project on its own line', () async {
      storage
        ..put('Band/a.rpp', r'<REAPER_PROJECT  <TRACK')
        ..put('Band/b.rpp', r'<REAPER_PROJECT  <TRACK');

      final plan = await attach();

      // One item for the kept file, naming both projects.
      expect(plan.blocked.items[ReportKind.projectUnreadable], [
        const ReportItem('Band/hat.wav', 'Band/a.rpp\nBand/b.rpp'),
      ]);
      expect(countPlan(plan).blocked, 1);
    });

    test('names each kept file once', () async {
      storage
        ..put('Band/snare.wav', 'snare')
        ..put('Band/bad.rpp', r'<REAPER_PROJECT  <TRACK');
      const fixes = [
        AttachFile('Band/hat.wav', song),
        AttachFile('Band/snare.wav', song),
      ];

      final plans = [
        for (final fix in fixes) planFix(fix, await gatherFix(storage, fix)),
      ];

      expect(
        [
          for (final plan in plans)
            plan.blocked.items[ReportKind.projectUnreadable]!.single.path,
        ],
        ['Band/hat.wav', 'Band/snare.wav'],
      );
      expect(plans.map((plan) => countPlan(plan).blocked), [1, 1]);
    });

    test('is kept when a project of the library root cannot be read', () async {
      storage
        ..put('bad.rpp', r'<REAPER_PROJECT  <TRACK')
        ..put('Audio/x.wav', 'x');
      const fix = AttachFile('Audio/x.wav', song);

      final plan = planFix(fix, await gatherFix(storage, fix));

      expect(plan.operations, isEmpty);
      expect(
        plan.blocked.items[ReportKind.projectUnreadable]!.single.detail,
        'bad.rpp',
      );
    });

    test('names the plugin and the project apart', () async {
      storage.put('Band/tracks.rpp', project(utf16le(r'D:\kits\Hat.wav')));

      final plan = await attach(
        usage: {
          'Band/hat.wav': ['Band/Album/Song/v1/v1.rpp'],
        },
      );

      expect(plan.blocked.items.keys.toSet(), {
        ReportKind.referencedByPlugin,
        ReportKind.referencedByProject,
      });
    });
  });

  group('namedOutsideSources', () {
    const names = ['Kick.wav', 'snare.wav'];

    test('finds a name in plain text, ignoring case', () {
      final text = '<REAPER_PROJECT\n  NOTES "use KICK.WAV here"\n>\n';
      expect(namedOutsideSources(text, names), {'Kick.wav'});
    });

    test('ignores the FILE line of a SOURCE chunk', () {
      final text = [
        '<REAPER_PROJECT',
        '  <SOURCE WAVE',
        r'    FILE "Media\Kick.wav"',
        '  >',
        '>',
      ].join('\n');
      expect(namedOutsideSources(text, names), isEmpty);
    });

    test('finds a name in a plugin state, as UTF-8 and as UTF-16LE', () {
      for (final state in [
        utf8.encode(r'sample=C:\Samples\KICK.wav;'),
        utf16le(r'C:\Samples\snare.wav'),
        [0, ...utf16le('snare.wav')],
      ]) {
        final found = namedOutsideSources(project(state), names);
        expect(found, hasLength(1), reason: '$state');
      }
    });

    test('finds nothing in a state naming no file', () {
      expect(
        namedOutsideSources(project(utf8.encode('nothing here')), names),
        isEmpty,
      );
    });

    String item(String name, {String extra = '', String wrap = 'ITEM'}) => [
      '<REAPER_PROJECT',
      '  <TRACK',
      '    <$wrap',
      '      <SOURCE MIDI',
      '        HASDATA 1 960 QN',
      '      >',
      '      <EXT',
      '        ORIGINAL_FILENAME "C:\\Kits\\$name"',
      '      >',
      '    >',
      if (extra.isNotEmpty) '    $extra',
      '  >',
      '>',
    ].join('\n');

    test('ignores ORIGINAL_FILENAME in the EXT chunk of an ITEM', () {
      expect(namedOutsideSources(item('Kick.wav'), names), isEmpty);
    });

    test('finds that name when named elsewhere too', () {
      final text = item('Kick.wav', extra: 'NOTES "kick.wav"');
      expect(namedOutsideSources(text, names), {'Kick.wav'});
      final state = [
        item('Kick.wav'),
        ...lines(utf8.encode('Kick.wav')),
      ].join('\n');
      expect(namedOutsideSources(state, names), {'Kick.wav'});
    });

    test('still searches ORIGINAL_FILENAME outside an ITEM EXT chunk', () {
      expect(namedOutsideSources(item('Kick.wav', wrap: 'TRACKX'), names), {
        'Kick.wav',
      });
      final direct = [
        '<REAPER_PROJECT',
        '  <ITEM',
        '    ORIGINAL_FILENAME "Kick.wav"',
        '  >',
        '>',
      ].join('\n');
      expect(namedOutsideSources(direct, names), {'Kick.wav'});
    });

    String takes({String extra = '', String trackName = ''}) => [
      '<REAPER_PROJECT',
      '  <TRACK',
      if (trackName.isNotEmpty) '    NAME $trackName',
      '    <ITEM',
      '      NAME "Kick.wav"',
      '      <SOURCE WAVE',
      '        FILE "a.wav"',
      '      >',
      '      TAKE',
      '      NAME snare.wav',
      '      <SOURCE WAVE',
      '        FILE "b.wav"',
      '      >',
      '    >',
      if (extra.isNotEmpty) '    $extra',
      '  >',
      '>',
    ].join('\n');

    test('ignores the NAME lines of an ITEM, take names included', () {
      expect(namedOutsideSources(takes(), names), isEmpty);
    });

    test('finds a take name when a plugin state names it too', () {
      final state = [takes(), ...lines(utf8.encode('snare.wav'))].join('\n');
      expect(namedOutsideSources(state, names), {'snare.wav'});
    });

    test('still searches a NAME line outside an ITEM', () {
      expect(namedOutsideSources(takes(trackName: 'Kick.wav'), names), {
        'Kick.wav',
      });
    });

    test('ignores the take names of a real fixture', () {
      final text = File('../../test/fixtures/tracks.rpp').readAsStringSync();
      expect(namedOutsideSources(text, ['02-Kick-261108_1909.wav']), isEmpty);
    });

    test('ignores the imported file name of a real fixture', () {
      final text = File('../../test/fixtures/subproject.rpp')
          .readAsStringSync();
      expect(namedOutsideSources(text, ['subproject-child.rpp']), isEmpty);
    });
  });

  group('a file named only by an item ORIGINAL_FILENAME', () {
    String text(String state) => [
      '<REAPER_PROJECT 0.1 "7.0" 0',
      '  RECORD_PATH "Media" ""',
      '  <TRACK',
      '    <ITEM',
      '      <SOURCE MIDI',
      '        HASDATA 1 960 QN',
      '      >',
      '      <EXT',
      r'        ORIGINAL_FILENAME "C:\Toontrack\Fill 6.mid"',
      '      >',
      '    >',
      if (state.isNotEmpty) ...[
        '    <FXCHAIN',
        '      <VST "VST: Sampler" sampler.dll 0 "" 1 ""',
        ...lines(utf8.encode(state)).map((l) => '        $l'),
        '      >',
        '    >',
      ],
      '  >',
      '>',
      '',
    ].join('\n');

    Future<Report> organize(String project) async {
      final storage = MemoryStorage()
        ..put('$song/tracks.rpp', project)
        ..put('$song/audio-files/Fill 6.mid', 'mid');
      final fix = OrganizeTitle(song, song, [
        const FixVersion('$song/tracks.rpp', folder: 'tracks', label: 'tracks'),
      ], level: 'title');
      return applyPlan(storage, planFix(fix, await gatherFix(storage, fix)));
    }

    test('is not reported as referenced by a plugin', () async {
      final report = await organize(text(''));
      expect(report.items.containsKey(ReportKind.referencedByPlugin), isFalse);
    });

    test('is reported when a plugin state names it too', () async {
      final report = await organize(text(r'C:\kits\Fill 6.mid'));
      expect(report.items[ReportKind.referencedByPlugin], isNotNull);
    });
  });

  group('a file named only by a take name', () {
    test('is not reported as referenced by a plugin', () async {
      final storage = MemoryStorage()
        ..put(
          '$song/tracks.rpp',
          [
            '<REAPER_PROJECT 0.1 "7.0" 0',
            '  <TRACK',
            '    <ITEM',
            '      NAME "take.wav"',
            '      <SOURCE WAVE',
            r'        FILE ".\audio-files\take.wav"',
            '      >',
            '    >',
            '  >',
            '>',
            '',
          ].join('\n'),
        )
        ..put('$song/other.rpp', '<REAPER_PROJECT 0.1 "7.0" 0\n>\n')
        ..put('$song/old/audio-files/take.wav', 'wav');
      final fix = OrganizeTitle(song, song, [
        const FixVersion('$song/tracks.rpp', folder: 'tracks', label: 'tracks'),
        const FixVersion('$song/other.rpp', folder: 'other', label: 'other'),
      ], level: 'title');
      final report = await applyPlan(
        storage,
        planFix(fix, await gatherFix(storage, fix)),
      );
      expect(report.items.containsKey(ReportKind.referencedByPlugin), isFalse);
    });
  });

  group('a file named by a plugin state', () {
    late MemoryStorage storage;

    for (final (label, state) in [
      ('UTF-8', utf8.encode(r'file=D:\kits\Hat.wav;')),
      ('UTF-16LE', utf16le(r'D:\kits\Hat.wav')),
    ]) {
      group(label, () {
        setUp(() {
          storage = MemoryStorage()
            ..put(
              '$song/tracks.rpp',
              project(state, media: [r'samples\loose.wav']),
            )
            ..put('$song/samples/hat.wav', 'hat')
            ..put('$song/samples/loose.wav', 'loose');
        });

        test('is left in place by the organization, and reported', () async {
          final fix = OrganizeTitle(song, song, [
            const FixVersion(
              '$song/tracks.rpp',
              folder: 'tracks',
              label: 'tracks',
            ),
          ], level: 'title');

          final report = await applyPlan(
            storage,
            planFix(fix, await gatherFix(storage, fix)),
          );

          expect(storage.files, contains('$song/samples/hat.wav'));
          final reported = report.items[ReportKind.referencedByPlugin]!;
          expect(reported.map((i) => i.path), ['$song/samples/hat.wav']);
          expect(reported.single.detail, '$song/tracks.rpp');
          expect(report.items[ReportKind.mediaMoved]!.map((i) => i.path), [
            '$song/Versions/tracks/Media/loose.wav',
          ]);
        });
      });
    }
  });
}
