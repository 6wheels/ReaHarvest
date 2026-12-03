import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reaharvest/demo_titles.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

Title _title({
  List<String> tags = const [],
  List<Version> versions = const [],
  int trashed = 0,
}) => Title(
  id: NodeId.generate(),
  libraryId: const LibraryId('l'),
  path: 'A/T',
  levels: const {},
  tags: tags,
  versions: versions,
  trashedVersions: trashed,
);

bool _matches(TitleFilter filter, Title t, {bool missingMedia = false}) =>
    matchesFilter(
      filter,
      t,
      library: null,
      missingPlugins: false,
      missingMedia: missingMedia,
      toAdopt: false,
    );

void main() {
  test('the tags filter matches one chosen tag, ignoring case', () {
    final t = _title(tags: ['Rock', 'live']);
    expect(_matches(const TitleFilter(tags: {'rock'}), t), isTrue);
    expect(_matches(const TitleFilter(tags: {'jazz', 'LIVE'}), t), isTrue);
    expect(_matches(const TitleFilter(tags: {'jazz'}), t), isFalse);
    expect(_matches(const TitleFilter(), _title()), isTrue);
  });

  test('the missing media filter follows the flag of the title', () {
    const filter = TitleFilter(missingMedia: true);
    expect(_matches(filter, _title(), missingMedia: true), isTrue);
    expect(_matches(filter, _title()), isFalse);
  });

  test('the no version filter matches a title with every version trashed', () {
    final version = Version(
      fileName: 'v/v.rpp',
      modified: DateTime(2026),
      size: 1,
    );
    const filter = TitleFilter(noVersion: true);
    expect(_matches(filter, _title(trashed: 2)), isTrue);
    expect(_matches(filter, _title(trashed: 1, versions: [version])), isFalse);
    expect(_matches(filter, _title()), isFalse);
    expect(hasNoVersion(_title(trashed: 1)), isTrue);
  });

  test('the new criteria are saved, and old filters still read', () {
    const filter = TitleFilter(
      tags: {'rock'},
      missingMedia: true,
      noVersion: true,
    );
    expect(filter.isEmpty, isFalse);
    final back = TitleFilter.fromJson(filter.toJson());
    expect(back.tags, {'rock'});
    expect(back.missingMedia, isTrue);
    expect(back.noVersion, isTrue);
    expect(const TitleFilter(tags: {'a'}).copyWith(tags: {}).isEmpty, isTrue);
    expect(const TitleFilter().toJson(), isEmpty);
    // Level values were saved under `tags`.
    final legacy = TitleFilter.fromJson({
      'tags': {
        'artist': ['X'],
      },
    });
    expect(legacy.levels, {
      'artist': {'X'},
    });
    expect(legacy.tags, isEmpty);
  });

  test('options and flags come from the known data', () {
    final titles = demoTitles();
    final tagged = [
      Title(
        id: const NodeId('t1'),
        libraryId: titles.first.libraryId,
        path: 'X',
        levels: const {},
        tags: const ['Rock', 'Live'],
      ),
      Title(
        id: const NodeId('t2'),
        libraryId: titles.first.libraryId,
        path: 'Y',
        levels: const {},
        tags: const ['rock'],
        trashedVersions: 1,
      ),
    ];
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(
            identity: const LocalIdentity(MemberId('M'), 'Alice'),
            libraries: [
              LibraryEntry(
                id: titles.first.libraryId,
                displayName: 'Demo',
                workspaceRoot: '/music',
              ),
            ],
          ),
        ),
        titlesProvider.overrideWithValue([...titles, ...tagged]),
        indexedLibrariesProvider.overrideWithValue({}),
        issuesProvider.overrideWithValue([
          (
            library: titles.first.libraryId,
            source: RootKind.workspace,
            kind: ReportKind.missingMedia,
            item: ReportItem(
              '${titles.first.path}/${titles.first.versions.first.fileName}',
            ),
          ),
          (
            library: titles.first.libraryId,
            source: RootKind.workspace,
            kind: ReportKind.externalMedia,
            item: ReportItem(
              '${titles[1].path}/${titles[1].versions.first.fileName}',
            ),
          ),
        ]),
        toAdoptProvider.overrideWithValue(const []),
        titlesMissingPluginsProvider.overrideWithValue(const {}),
      ],
    );
    addTearDown(container.dispose);
    final options = container.read(filterOptionsProvider);
    expect(options.tags, ['Live', 'Rock']);
    expect(options.noVersion, isTrue);
    expect(options.missingMedia, isTrue);
    expect(container.read(titlesMissingMediaProvider), {titles.first.id});
  });
}
