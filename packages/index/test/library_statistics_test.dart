import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:test/test.dart';

void main() {
  final t0 = DateTime(2026);
  const lib1 = LibraryId('one');
  const lib2 = LibraryId('two');

  IndexedFile file(String path, int size) =>
      (path: path, stamp: (size: size, modified: t0), hash: null);

  Version version(
    String name,
    int size, {
    int? items,
    DateTime? modified,
    List<PluginRef> plugins = const [],
  }) => Version(
    fileName: '$name/$name.RPP',
    modified: modified ?? t0,
    size: size,
    folder: name,
    sizes: {SizeCategory.project: size},
    itemCount: items,
    plugins: plugins,
    metadata: VersionMetadata(id: VersionId(name)),
  );

  Title title(
    String path,
    List<Version> versions, {
    LibraryId library = lib1,
    RootKind source = RootKind.workspace,
    int trash = 0,
    int backups = 0,
    Map<String, String> statuses = const {},
  }) => Title(
    id: NodeId('$library/$path/${source.name}'),
    libraryId: library,
    path: path,
    levels: const {},
    versions: versions,
    versionStatuses: {
      for (final MapEntry(:key, :value) in statuses.entries) key: value,
    },
    trashSize: trash,
    backupCount: backups,
    source: source,
  );

  PluginRef plugin(String name) =>
      PluginRef(kind: 'VST3', name: name, identifier: '$name.vst3');

  LibraryStatistics stats(
    List<Title> titles, {
    Map<String, List<IndexedFile>> files = const {},
    bool Function(PluginRef)? isMissing,
  }) => LibraryStatistics(
    titles,
    filesOf: (t) => files[t.path] ?? const [],
    isMissing: isMissing,
  );

  test('has zeros and no extremes without a title', () {
    final s = stats(const []);
    expect([
      s.titles,
      s.versions,
      s.backups,
      s.size,
      s.reclaimable,
      s.done,
    ], everyElement(0));
    expect(s.averageVersions, 0);
    expect(s.mostVersions, isNull);
    expect(s.mostItems, isNull);
    expect(s.libraries, isEmpty);
    expect(s.largestAssets, isEmpty);
    expect(s.missingPlugins, isEmpty);
    expect(s.byStatus.values, everyElement(0));
  });

  test('sums the overview figures', () {
    final a = title('a', [version('v1', 10), version('v2', 20)], backups: 3);
    final b = title('b', [version('v1', 5)], trash: 100, backups: 1);
    final s = stats([a, b]);
    expect(s.titles, 2);
    expect(s.versions, 3);
    expect(s.backups, 4);
    expect(s.size, 135);
    expect(s.reclaimable, 100);
    expect(s.averageVersions, 1.5);
    expect(s.mostVersions!.title, a);
    expect(s.mostVersions!.count, 2);
  });

  test('counts a title of two roots once, the workspace copy first', () {
    final repo = title('a', [version('v1', 10)], source: RootKind.repository);
    final work = title('a', [version('v1', 30)]);
    for (final titles in [
      [repo, work],
      [work, repo],
    ]) {
      final s = stats(titles);
      expect(s.titles, 1);
      expect(s.size, 30);
    }
    expect(stats([repo]).size, 10);
    // The same path in another library is another title.
    expect(stats([work, title('a', [], library: lib2)]).titles, 2);
  });

  test('lists the libraries, the biggest first', () {
    final s = stats([
      title('a', [version('v', 10)]),
      title('b', [version('v', 5)], library: lib2),
      title('c', [version('v', 50)], library: lib2),
    ]);
    expect(s.libraries, [
      (library: lib2, titles: 2, versions: 2, size: 55),
      (library: lib1, titles: 1, versions: 1, size: 10),
    ]);
  });

  test('counts the titles per status, done and not done', () {
    final s = stats([
      title('a', [version('v', 1)], statuses: {'v': 'idea'}),
      title(
        'b',
        [version('v', 1), version('w', 1)],
        statuses: {'v': 'idea', 'w': 'mixing'},
      ),
      title('c', [version('v', 1)], statuses: {'v': 'done'}),
      title('d', [version('v', 1)], statuses: {'v': 'custom'}),
      title('f', [version('v', 1)], statuses: {'v': 'banjo'}),
      title('e', [version('v', 1)]),
    ]);
    expect(s.byStatus.keys.take(5), Title.defaultStatuses);
    expect(s.byStatus, {
      'idea': 1,
      'writing': 0,
      'recording': 0,
      'mixing': 1,
      'done': 1,
      'banjo': 1,
      'custom': 1,
    });
    expect(s.byStatus.keys.toList().sublist(5), ['banjo', 'custom']);
    expect(s.withoutStatus, 1);
    expect(s.done, 1);
    expect(s.notDone, 5);
  });

  test('lists the five largest versions, titles and assets', () {
    final titles = [
      for (var i = 0; i < 4; i++)
        title('t$i', [version('v1', 10 * (i + 1)), version('v2', i + 1)]),
    ];
    final s = stats(
      titles,
      files: {
        't0': [
          file('t0/Assets/a.pdf', 7),
          file('t0/assets/deep/b.png', 9),
          file('t0/Assets', 1),
          file('t0/Other/c.txt', 1),
          file('t1/Assets/not-mine.pdf', 99),
        ],
        't1': [for (var i = 0; i < 5; i++) file('t1/Assets/$i.txt', i)],
      },
    );
    expect(s.largestVersions, hasLength(5));
    expect(s.largestVersions.first.title, titles[3]);
    expect(s.largestVersions.first.version.size, 40);
    expect(s.largestTitles.map((e) => e.title), [
      titles[3],
      titles[2],
      titles[1],
      titles[0],
    ]);
    expect(s.largestAssets.map((a) => (a.path, a.size)), [
      ('deep/b.png', 9),
      ('a.pdf', 7),
      ('4.txt', 4),
      ('3.txt', 3),
      ('2.txt', 2),
    ]);
    expect(s.largestAssets.first.title, titles[0]);
  });

  test('finds the title with the most items in its latest version', () {
    final a = title('a', [
      version('old', 1, items: 500, modified: DateTime(2020)),
      version('new', 1, items: 3, modified: DateTime(2026)),
    ]);
    final b = title('b', [version('v', 1, items: 8)]);
    expect(stats([a, b]).mostItems!.title, b);
    expect(stats([a, b]).mostItems!.count, 8);
    expect(
      stats([
        title('c', [version('v', 1)]),
      ]).mostItems,
      isNull,
    );
  });

  test('counts the missing plugins once per title, the most used first', () {
    final eq = plugin('Eq');
    final comp = plugin('Comp');
    final fine = plugin('Fine');
    final s = stats([
      title('a', [
        version('v1', 1, plugins: [eq, comp, fine]),
        version('v2', 1, plugins: [eq]),
      ]),
      title('b', [
        version('v', 1, plugins: [comp, eq]),
      ]),
      title('c', [
        version('v', 1, plugins: [comp]),
      ]),
    ], isMissing: (p) => p != fine);
    expect(s.missingPlugins.map((m) => (m.plugin.name, m.titles)), [
      ('Comp', 3),
      ('Eq', 2),
    ]);
  });

  test('gives a library without a title its row with zeros', () {
    final s = LibraryStatistics(
      [
        title('a', [version('v', 10)]),
      ],
      libraries: const [lib2, lib1],
      filesOf: (_) => const [],
    );
    expect(s.libraries, [
      (library: lib1, titles: 1, versions: 1, size: 10),
      (library: lib2, titles: 0, versions: 0, size: 0),
    ]);
    expect(stats(const []).libraries, isEmpty);
  });

  test('computes the lists once', () {
    final s = stats([
      title('a', [version('v', 10)]),
    ]);
    expect(identical(s.largestTitles, s.largestTitles), isTrue);
    expect(identical(s.largestVersions, s.largestVersions), isTrue);
    expect(identical(s.largestAssets, s.largestAssets), isTrue);
    expect(identical(s.libraries, s.libraries), isTrue);
    expect(identical(s.byStatus, s.byStatus), isTrue);
    expect(identical(s.missingPlugins, s.missingPlugins), isTrue);
  });

  test('groups the files by title folder in one pass', () {
    final a = title('x/a', const []);
    final b = title('x/b', const []);
    final grouped = filesByTitlePath(
      [a, b],
      [
        file('x/a/Assets/s.pdf', 1),
        file('x/a/v/v.RPP', 2),
        file('x/b/v/v.RPP', 3),
        file('x/ab/v.RPP', 4),
        file('y/c.txt', 5),
      ],
    );
    expect(grouped['x/a']!.map((f) => f.path), [
      'x/a/Assets/s.pdf',
      'x/a/v/v.RPP',
    ]);
    expect(grouped['x/b']!.map((f) => f.path), ['x/b/v/v.RPP']);
    // The root of a free tree holds everything.
    final root = filesByTitlePath([title('', const [])], [file('a/b.rpp', 1)]);
    expect(root['']!, hasLength(1));
  });
}
