import 'dart:async';
import 'dart:math';

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/state/library_catalog.dart';
import 'package:reaharvest/state/migration_actions.dart';
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/tasks.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';
import 'package:reaharvest/ui/to_sort/candidate_card.dart';
import 'package:reaharvest/ui/to_sort/to_sort_list.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'helpers.dart';

const _band = LibraryEntry(
  id: LibraryId('band'),
  displayName: 'Band',
  workspaceRoot: '/music/Band',
);
const _archive = LibraryEntry(
  id: LibraryId('archive'),
  displayName: 'Archive',
  workspaceRoot: '/music/Archive',
);
const _collab = LibraryEntry(
  id: LibraryId('collab'),
  displayName: 'Collab',
  workspaceRoot: '/music/Workspace',
  repositoryRoot: '/drive/Collab',
);
const _alice = Member(MemberId('alice'), 'Alice');
const _title = LayoutLevel('title');

Library _library(LibraryEntry entry, {List<Member> members = const []}) =>
    Library(
      id: entry.id,
      mode: LibraryMode.local,
      layout: Layout.classic(),
      members: members,
    );

Version _version(String fileName) =>
    Version(fileName: fileName, modified: DateTime(2026), size: 0);

Title _indexed(LibraryEntry entry, String path) =>
    Title(id: NodeId(path), libraryId: entry.id, path: path, levels: const {});

/// A title placed too high under a folder at the wrong level: both moves
/// composed (SPEC §5.8 step 4), a project in a member subfolder.
final _composed = ScanCandidate(
  root: 'Jazz/Song',
  versions: [_version('Alice/take.rpp'), _version('mix.rpp')],
  issues: Report({
    ReportKind.titleTooHigh: const [
      ReportItem.misplaced(
        'Jazz/Song',
        level: _title,
        target: 'Jazz/_Unassigned/Song',
      ),
    ],
    ReportKind.misplacedLevel: [
      ReportItem.misplaced(
        'Jazz',
        level: Layout.classic().levels.first,
        target: 'Rock',
      ),
    ],
    ReportKind.projectInTitleFolder: const [
      ReportItem('Jazz/Song/Alice/take.rpp'),
    ],
  }),
);

/// A copy of a version of another title.
final _copy = ScanCandidate(
  root: 'Artist/Album/Copy',
  title: 'Artist/Album/Song',
  versions: [_version('v/v.rpp')],
  issues: const Report({
    ReportKind.knownVersionElsewhere: [
      ReportItem.misplaced(
        'Artist/Album/Copy/v/v.rpp',
        level: _title,
        target: 'Artist/Album/Song',
      ),
    ],
  }),
);

/// A copy of a version of another title, placed too high: attached, so no
/// move of its folder.
final _copyHigh = ScanCandidate(
  root: 'Jazz/Copy',
  title: 'Artist/Album/Song',
  versions: [_version('v/v.rpp')],
  issues: const Report({
    ReportKind.titleTooHigh: [
      ReportItem.misplaced(
        'Jazz/Copy',
        level: _title,
        target: 'Jazz/_Unassigned/Copy',
      ),
    ],
  }),
);

/// A title without problem: no card.
final _clean = ScanCandidate(
  root: 'Artist/Album/Song',
  title: 'Artist/Album/Song',
  versions: [_version('v1/v1.rpp')],
);

/// The libraries shown, changed by a rescan.
class _ToSort extends Notifier<List<ToSortLibrary>> {
  _ToSort(this.initial);

  final List<ToSortLibrary> initial;

  @override
  List<ToSortLibrary> build() => initial;

  void rescan(List<ToSortLibrary> libraries) => state = libraries;
}

/// Migration actions recording the fixes, their plans given by [plans];
/// a preview tells [progress], then its plans come once [hold] completes.
class _Migration extends MigrationActions {
  _Migration(super.ref);

  final fixed = <(LibraryId, List<MigrationFix>)>[];
  final previewed = <List<MigrationFix>>[];
  final previewedSources = <RootKind>[];
  final fixedSources = <RootKind>[];
  Map<String, MediaPlan> plans = const {};
  List<PreviewProgress> progress = const [];
  Completer<void>? hold;
  Object? previewError;
  Object? fixError;
  var cancelled = 0;

  @override
  PlanPreview preview(
    LibraryId library,
    List<MigrationFix> fixes, {
    RootKind source = RootKind.workspace,
    void Function(PreviewProgress progress)? onProgress,
  }) {
    previewed.add(fixes);
    previewedSources.add(source);
    // After the dialog is built, as from the isolate.
    final told = Future.microtask(() {
      for (final p in progress) {
        onProgress?.call(p);
      }
      return hold?.future;
    });
    return (
      plans: switch (previewError) {
        final error? => Future.error(error),
        null => told.then(
          (_) => {
            for (final f in fixes)
              f.path:
                  plans[f.path] ??
                  (
                    operations: const <MediaOperation>[],
                    blocked: const Report(),
                  ),
          },
        ),
      },
      cancel: () async => cancelled++,
    );
  }

  @override
  Future<Report?> fix(
    LibraryId library,
    List<MigrationFix> fixes, {
    RootKind source = RootKind.workspace,
  }) async {
    if (fixError case final error?) throw error;
    fixed.add((library, fixes));
    fixedSources.add(source);
    return const Report();
  }
}

/// A catalog recording the ends of organization, or refusing them.
class _Catalog extends LibraryCatalog {
  _Catalog(super.ref);

  final finished = <LibraryId>[];
  FinishRefused? refusal;
  var cancelled = false;

  @override
  Future<void> finish(LibraryId id) async {
    if (cancelled) throw const TaskCancelled();
    if (refusal case final refusal?) throw refusal;
    finished.add(id);
  }
}

void main() {
  late _Catalog catalog;
  late _Migration migration;
  late _ToSort toSort;
  late ProviderContainer container;

  Future<void> pump(
    WidgetTester tester,
    List<ToSortLibrary> libraries, {
    MemberId me = const MemberId('M'),
    ToSortCard? focus,
  }) async {
    tester.view.physicalSize = const Size(1000, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    toSort = _ToSort(libraries);
    final provider = NotifierProvider<_ToSort, List<ToSortLibrary>>(
      () => toSort,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(
            AppSettings(identity: LocalIdentity(me, 'Me')),
          ),
          settingsProvider.overrideWith(MemorySettings.new),
          libraryCatalogProvider.overrideWith((ref) => catalog = _Catalog(ref)),
          toSortProvider.overrideWith((ref) => ref.watch(provider)),
          migrationActionsProvider.overrideWith(
            (ref) => migration = _Migration(ref),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              theme: buildTheme(Brightness.dark),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(body: ToSortList(focus: focus)),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    container.read(migrationActionsProvider);
    container.read(libraryCatalogProvider);
  }

  ToSortLibrary band({
    List<ScanCandidate> candidates = const [],
    List<Title> titles = const [],
    Report issues = const Report(),
    List<String> corrupted = const [],
    List<String> orphanNodes = const [],
    List<Member> members = const [],
    RootKind source = RootKind.workspace,
  }) => (
    entry: _band,
    source: source,
    library: _library(_band, members: members),
    scan: ScanResult(
      candidates: candidates,
      titles: titles,
      issues: issues,
      corrupted: corrupted,
      orphanNodes: orphanNodes,
    ),
  );

  /// The text field labeled [label] in the card of the project [project].
  Finder field(String label, {int index = 0}) => find
      .ancestor(of: find.text(label), matching: find.byType(TextField))
      .at(index);

  /// The force switch of the first card: the last one of its switches.
  Finder forceSwitch() => find
      .descendant(
        of: find.byType(CandidateCard).first,
        matching: find.byType(LightSwitch),
      )
      .last;

  Future<void> pick(WidgetTester tester, Finder dropdown, String option) async {
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  /// Presses "Fix…", then confirms the preview.
  Future<void> fixAll(WidgetTester tester, String confirm) async {
    await tester.tap(find.text('Fix…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(confirm).last);
    await tester.pumpAndSettle();
  }

  testWidgets('one card per title candidate with a problem, with its fix', (
    tester,
  ) async {
    await pump(tester, [
      band(candidates: [_composed, _copy, _clean], members: [_alice]),
    ]);

    expect(find.byType(CheckRow), findsWidgets);
    expect(find.text('Song'), findsOne);
    expect(find.text('Copy'), findsOne);
    expect(find.text('Titles placed too high · 1'), findsOne);
    expect(find.text('Projects outside a version folder · 1'), findsOne);
    expect(find.text('Owner'), findsWidgets);
    expect(find.text('Member'), findsNothing);
    expect(
      find.text('Organize into version folders at Rock/_Unassigned/Song'),
      findsOne,
    );
    expect(find.text('Move Jazz/Song → Jazz/_Unassigned/Song'), findsOne);
    expect(
      find.text('Attach the versions to the title Artist/Album/Song'),
      findsOne,
    );
    // The member from its subfolder, the label from the file name.
    expect(find.text('Alice'), findsOne);
    // The other card has a member field too.
    expect(find.text('No member'), findsNWidgets(2));
    expect(find.text('Alice/take.rpp'), findsOne);
    expect(find.text('0 selected'), findsOne);

    // The ancestor move dropped: the target computed without it.
    await tester.tap(find.text('Move Jazz → Rock'));
    await tester.pumpAndSettle();
    expect(
      find.text('Organize into version folders at Jazz/_Unassigned/Song'),
      findsOne,
    );

    // A label is required, a folder name checked.
    await tester.enterText(field('Label', index: 1), '');
    await tester.pumpAndSettle();
    expect(find.text('A label is required'), findsOne);
    expect(
      find.text('Check the label and the folder of every version.'),
      findsOne,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Fix…'))
          .onPressed,
      isNull,
    );
    await tester.enterText(field('Label', index: 1), 'Final mix');
    await tester.tap(find.byType(LightSwitch).at(1));
    await tester.pump();
    await tester.enterText(field('Folder', index: 1), 'a/b');
    await tester.pumpAndSettle();
    expect(find.text('Invalid folder name'), findsOne);
    await tester.enterText(field('Folder', index: 1), 'Assets');
    await tester.pumpAndSettle();
    expect(find.text('Invalid folder name'), findsNothing);
    expect(find.text('Reserved name: “ (2)” will be added'), findsOne);

    // A member, one status for every version, forced.
    await pick(tester, find.text('No member').first, 'Alice');
    await pick(tester, find.text('No status').first, 'Mixing');
    await tester.tap(forceSwitch());
    await tester.pumpAndSettle();

    // Only the selected card is fixed.
    await tester.tap(find.text('Song'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOne);
    await fixAll(tester, 'Fix 1 item');

    final (library, [fix]) = migration.fixed.single;
    expect(library, _band.id);
    expect('$fix', '''
organizeTitle Jazz/Song -> Jazz/_Unassigned/Song, forced
  Jazz/Song/Alice/take.rpp -> take, take, alice, mixing
  Jazz/Song/mix.rpp -> Assets, Final mix, alice, mixing''');

    // One status per version, a version without any.
    await tester.tap(find.text('Same status for every version').first);
    await tester.pumpAndSettle();
    await pick(tester, find.text('No status').first, 'Done');
    await fixAll(tester, 'Fix 1 item');
    expect(
      [for (final v in migration.fixed.last.$2.single.versions) v.status],
      ['done', null],
    );

    // Select all, then none: every card fixed.
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOne);
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOne);
    await fixAll(tester, 'Fix 2 items');
    expect(
      [for (final f in migration.fixed.last.$2) f.kind],
      ['organizeTitle', 'attachVersions'],
    );
  });

  testWidgets('shows the card asked for first (#84)', (tester) async {
    await pump(tester, [
      band(candidates: [_composed, _copy, _clean], members: [_alice]),
    ]);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Song'), lessThan(top('Copy')));

    await pump(
      tester,
      [
        band(candidates: [_composed, _copy, _clean], members: [_alice]),
      ],
      focus: ((_band.id, RootKind.workspace), _copy.root),
    );
    expect(top('Copy'), lessThan(top('Song')));
    // A card that is not there changes nothing.
    await pump(
      tester,
      [
        band(candidates: [_composed, _copy, _clean], members: [_alice]),
      ],
      focus: ((_band.id, RootKind.workspace), 'Nothing'),
    );
    expect(top('Song'), lessThan(top('Copy')));
  });

  testWidgets('a change on a card rebuilds that card and the counter only', (
    tester,
  ) async {
    await pump(tester, [
      band(candidates: [_composed, _copy]),
    ]);
    final rebuilt = <Widget>[];
    debugOnRebuildDirtyWidget = (e, _) => rebuilt.add(e.widget);
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    await tester.enterText(field('Label'), '');
    await tester.pump();

    expect(
      [
        for (final w in rebuilt)
          if (w is CandidateCard) w.title,
      ],
      ['Song'],
    );
    expect(rebuilt.whereType<ToSortList>(), isEmpty);
    // The counter follows: the empty label blocks "Fix…".
    expect(
      find.text('Check the label and the folder of every version.'),
      findsOne,
    );
  });

  group('scroll extent (#234)', () {
    /// A card of uneven height: 1 to 4 versions, a move for one in three.
    /// One in [long] cards has a long folder: its fix and its move wrap,
    /// a height the estimate misses (one line each).
    ScanCandidate uneven(int i, {int extra = 0, int long = 30}) {
      final high = i % 3 == 0;
      final folder = high && i % long == 0 ? 'Jazz/${'Long' * 20}' : 'Jazz';
      final root = high ? '$folder/T$i' : 'Artist/Album/T$i';
      return ScanCandidate(
        root: root,
        versions: [
          for (var v = 0; v <= i % 4 + extra; v++) _version('v$v/v$v.rpp'),
        ],
        issues: Report({
          if (high)
            ReportKind.titleTooHigh: [
              ReportItem.misplaced(
                root,
                level: _title,
                target: '$folder/_Unassigned/T$i',
              ),
            ]
          else
            ReportKind.projectInTitleFolder: [ReportItem('$root/a.rpp')],
        }),
      );
    }

    ScrollPosition position(WidgetTester tester) =>
        tester.state<ScrollableState>(find.byType(Scrollable).first).position;

    /// The top of each card laid out, by title.
    Map<String, double> tops(WidgetTester tester) => {
      for (final e
          in find.byType(CandidateCard, skipOffstage: false).evaluate())
        (e.widget as CandidateCard).title: (e.renderObject! as RenderBox)
            .localToGlobal(Offset.zero)
            .dy,
    };

    /// The first card visible (the bottom of its entry of the list in
    /// view): its title and its top.
    (String, double) firstVisible(WidgetTester tester) {
      RenderBox entry(RenderObject card) {
        var box = card;
        while (box.parent is! RenderSliver) {
          box = box.parent!;
        }
        return box as RenderBox;
      }

      final cards = [
        for (final e
            in find.byType(CandidateCard, skipOffstage: false).evaluate())
          (
            (e.widget as CandidateCard).title,
            entry(e.renderObject!).localToGlobal(Offset.zero).dy,
            entry(e.renderObject!).size.height,
          ),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      final (title, top, _) = cards.firstWhere((c) => c.$2 + c.$3 > 0);
      return (title, top);
    }

    /// Jumps to the bottom, until the cards there are measured.
    Future<void> toBottom(WidgetTester tester) async {
      final scroll = position(tester);
      while (scroll.pixels < scroll.maxScrollExtent) {
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pump();
        await tester.pump();
      }
    }

    testWidgets('stays stable from top to bottom with 1,000 cards', (
      tester,
    ) async {
      await pump(tester, [
        band(candidates: [for (var i = 0; i < 1000; i++) uneven(i)]),
      ]);
      final scroll = position(tester);
      final extents = [scroll.maxScrollExtent];
      while (scroll.pixels < scroll.maxScrollExtent) {
        scroll.jumpTo(
          min(scroll.pixels + scroll.viewportDimension, scroll.maxScrollExtent),
        );
        await tester.pump();
        await tester.pump();
        extents.add(scroll.maxScrollExtent);
      }
      final variation =
          (extents.reduce(max) - extents.reduce(min)) / extents.last;
      expect(variation, lessThan(0.02));
      expect(find.text('T999'), findsOne);
    });

    testWidgets('keeps the first visible card on the way back up', (
      tester,
    ) async {
      await pump(tester, [
        band(candidates: [for (var i = 0; i < 1000; i++) uneven(i, long: 6)]),
      ]);
      await toBottom(tester);
      final scroll = position(tester);
      while (scroll.pixels > 0) {
        scroll.jumpTo(max(scroll.pixels - scroll.viewportDimension, 0));
        // Lays out the cards come near the view, then applies their
        // heights.
        await tester.pump();
        final (title, top) = firstVisible(tester);
        await tester.pump();
        expect(tops(tester)[title], closeTo(top, 0.5), reason: title);
      }
    });

    testWidgets('an animated scroll does not jump', (tester) async {
      await pump(tester, [
        band(candidates: [for (var i = 0; i < 60; i++) uneven(i, long: 3)]),
      ]);
      await toBottom(tester);
      final scroll = position(tester);
      const frame = Duration(milliseconds: 16);
      const step = 30.0;
      final frames = scroll.pixels ~/ step;
      unawaited(
        scroll.animateTo(0, duration: frame * frames, curve: Curves.linear),
      );
      await tester.pump();
      for (var i = 0; i < frames; i++) {
        final (title, top) = firstVisible(tester);
        await tester.pump(frame);
        if (tops(tester)[title] case final now?) {
          expect(now - top, inInclusiveRange(-0.5, step + 0.5), reason: title);
        }
      }
    });

    testWidgets('a rescan during an animated scroll does not jump', (
      tester,
    ) async {
      final cards = [for (var i = 0; i < 60; i++) uneven(i)];
      await pump(tester, [band(candidates: cards)]);
      await toBottom(tester);
      final scroll = position(tester);
      const frame = Duration(milliseconds: 16);
      const step = 30.0;
      final frames = scroll.pixels ~/ step;
      unawaited(
        scroll.animateTo(0, duration: frame * frames, curve: Curves.linear),
      );
      await tester.pump();
      await tester.pump(frame);
      final (title, _) = firstVisible(tester);
      final first = int.parse(title.substring(1));

      // The card above the first visible one gone.
      toSort.rescan([
        band(
          candidates: [
            for (var i = 0; i < cards.length; i++)
              if (i != first - 1) cards[i],
          ],
        ),
      ]);
      for (var i = 0; i < 5; i++) {
        final (title, top) = firstVisible(tester);
        await tester.pump(frame);
        if (tops(tester)[title] case final now?) {
          expect(now - top, inInclusiveRange(-0.5, step + 0.5), reason: title);
        }
      }
    });

    testWidgets('a drag goes on through the corrections', (tester) async {
      await pump(tester, [
        band(candidates: [for (var i = 0; i < 60; i++) uneven(i, long: 3)]),
      ]);
      await toBottom(tester);
      const step = 30.0;
      final gesture = await tester.startGesture(const Offset(500, 1200));
      await gesture.moveBy(const Offset(0, step));
      await tester.pump();
      for (var i = 0; i < 60; i++) {
        final (title, top) = firstVisible(tester);
        await gesture.moveBy(const Offset(0, step));
        await tester.pump();
        expect(tops(tester)[title], closeTo(top + step, 0.5), reason: title);
      }
      await gesture.up();
    });

    testWidgets('a change of width keeps the first visible card', (
      tester,
    ) async {
      await pump(tester, [
        band(candidates: [for (var i = 0; i < 40; i++) uneven(i, long: 3)]),
      ]);
      position(tester).jumpTo(6000);
      await tester.pump();
      await tester.pump();
      final (title, top) = firstVisible(tester);

      tester.view.physicalSize = const Size(800, 2400);
      await tester.pump();
      await tester.pump();

      expect(tops(tester)[title], closeTo(top, 0.5));
    });

    /// The first card visible after a jump to 3000, and its top: the one
    /// above it wholly out of view.
    Future<(int, double)> firstAt3000(
      WidgetTester tester,
      List<ScanCandidate> cards,
    ) async {
      await pump(tester, [band(candidates: cards)]);
      position(tester).jumpTo(3000);
      await tester.pump();
      await tester.pump();
      final (title, top) = firstVisible(tester);
      final first = int.parse(title.substring(1));
      expect(first, greaterThan(0));
      return (first, top);
    }

    testWidgets('a card changing height above keeps the first visible one', (
      tester,
    ) async {
      final cards = [for (var i = 0; i < 40; i++) uneven(i)];
      final (first, top) = await firstAt3000(tester, cards);
      final scroll = position(tester);
      final extent = scroll.maxScrollExtent;

      // Two versions added to the card above.
      toSort.rescan([
        band(
          candidates: [
            for (var i = 0; i < cards.length; i++)
              i == first - 1 ? uneven(i, extra: 2) : cards[i],
          ],
        ),
      ]);
      await tester.pump();
      await tester.pump();

      expect(scroll.maxScrollExtent, greaterThan(extent));
      expect(tops(tester)['T$first'], closeTo(top, 0.5));
    });

    testWidgets('a card gone above keeps the first visible one', (
      tester,
    ) async {
      final cards = [for (var i = 0; i < 40; i++) uneven(i)];
      final (first, top) = await firstAt3000(tester, cards);

      toSort.rescan([
        band(
          candidates: [
            for (var i = 0; i < cards.length; i++)
              if (i != first - 1) cards[i],
          ],
        ),
      ]);
      await tester.pump();
      await tester.pump();

      expect(find.text('T${first - 1}', skipOffstage: false), findsNothing);
      expect(tops(tester)['T$first'], closeTo(top, 0.5));
    });
  });

  testWidgets('keeps the selection through a rescan', (tester) async {
    await pump(tester, [
      band(candidates: [_composed, _copy]),
    ]);
    await tester.tap(find.text('Copy'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOne);

    // Still there after a rescan: still selected.
    toSort.rescan([
      band(candidates: [_copy, _composed]),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOne);
    // Gone, then back: the selection and the choices are forgotten.
    toSort.rescan([
      band(candidates: [_composed]),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOne);
    toSort.rescan([
      band(candidates: [_copy, _composed]),
      (
        entry: _archive,
        source: RootKind.workspace,
        library: _library(_archive),
        scan: ScanResult(candidates: [_copy]),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('0 selected'), findsOne);
    // The library named when several are shown.
    expect(find.text('Archive · Artist/Album'), findsOne);
    await tester.tap(find.text('Copy').first);
    await tester.pumpAndSettle();
    await fixAll(tester, 'Fix 1 item');
    expect(migration.fixed.single.$1, _band.id);
    expect(migration.fixed.single.$2.single.path, 'Artist/Album/Copy');
  });

  testWidgets('names both roots of a library, fixes each in its root', (
    tester,
  ) async {
    await pump(tester, [
      for (final (source, candidate) in [
        (RootKind.workspace, _composed),
        (RootKind.repository, _copy),
      ])
        (
          entry: _collab,
          source: source,
          library: _library(_collab),
          scan: ScanResult(candidates: [candidate]),
        ),
    ]);
    expect(find.text('Collab — Workspace · Jazz'), findsOne);
    expect(find.text('Collab — Repository · Artist/Album'), findsOne);

    await fixAll(tester, 'Fix 2 items');

    expect(migration.previewedSources, [
      RootKind.workspace,
      RootKind.repository,
    ]);
    expect(migration.fixedSources, [RootKind.workspace, RootKind.repository]);
    expect(
      [for (final (_, f) in migration.fixed) f.single.path],
      ['Jazz/Song', 'Artist/Album/Copy'],
    );
  });

  testWidgets('lists a title folder of a repository without node file, '
      'previews the node files created (#181)', (tester) async {
    final unorganized = ScanCandidate(
      root: 'Artist/Album/Song',
      versions: [_version('v1/v1.rpp')],
    );
    await pump(tester, [
      for (final source in [RootKind.workspace, RootKind.repository])
        (
          entry: _collab,
          source: source,
          library: _library(_collab),
          scan: ScanResult(candidates: [unorganized]),
        ),
    ]);
    // In the repository only: a workspace writes its node files.
    expect(find.byType(CandidateCard), findsOne);
    expect(find.text('Collab — Repository · Artist/Album'), findsOne);
    migration.plans = {
      'Artist/Album/Song': (
        operations: const [
          CreateTitle('Artist/Album/Song', 'title'),
          CreateNode('Artist', 'artist'),
          CreateNode('Artist/Album', 'album'),
        ],
        blocked: const Report(),
      ),
    };
    await tester.tap(find.text('Fix…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Artist/Album/Song').last);
    await tester.pumpAndSettle();
    for (final dir in ['Artist/Album/Song', 'Artist', 'Artist/Album']) {
      expect(find.text('Node file to create: $dir/.node.json'), findsOne);
    }
    expect(find.text('Nothing to change'), findsNothing);
  });

  testWidgets('previews the plan of each fix before running it', (
    tester,
  ) async {
    await pump(tester, [
      band(candidates: [_composed, _copy]),
    ]);
    migration.plans = {
      'Jazz/Song': (
        operations: const [
          CreateFolder('Jazz/Song/mix'),
          MoveFile('Jazz/Song/mix.rpp', 'Jazz/Song/mix/mix.rpp'),
          CopyFile('Jazz/x.wav', 'Jazz/Song/mix/Media/x.wav'),
          RewriteProject('Jazz/Song/mix/mix.rpp', {'x': 'y'}),
        ],
        blocked: const Report({
          ReportKind.missingMedia: [ReportItem('Jazz/Song/take.rpp', 'a.wav')],
        }),
      ),
      'Artist/Album/Copy': (
        operations: const [],
        blocked: const Report({
          ReportKind.fixFailed: [ReportItem('Artist/Album/Copy')],
        }),
      ),
    };
    await tester.tap(find.text('Fix…'));
    await tester.pumpAndSettle();

    expect(find.text('Move Jazz/Song → Rock/_Unassigned/Song'), findsOne);
    expect(
      find.text('1 to move · 1 to copy · 1 project to rewrite · 1 left as is'),
      findsOne,
    );
    expect(find.text('Preview: what will be done'), findsOne);
    await tester.tap(find.text('Move Jazz/Song → Rock/_Unassigned/Song'));
    await tester.pumpAndSettle();
    expect(
      find.text('Move Jazz/Song/mix.rpp → Jazz/Song/mix/mix.rpp'),
      findsOne,
    );
    expect(find.text('Rewrite Jazz/Song/mix/mix.rpp'), findsOne);
    expect(find.textContaining('a.wav'), findsOne);
    expect(find.byType(Led), findsNWidgets(2));

    // Cancelled: nothing fixed.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(migration.fixed, isEmpty);

    // A preview that fails.
    migration.previewError = StateError('unmounted');
    await tester.tap(find.text('Fix…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Preview unavailable'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(migration.cancelled, greaterThan(0));

    // A fix that throws is notified.
    migration
      ..previewError = null
      ..fixError = StateError('busy');
    await fixAll(tester, 'Fix 2 items');
    expect(
      container
          .read(tasksProvider)
          .single
          .label(lookupAppLocalizations(const Locale('en'))),
      contains('busy'),
    );
  });

  testWidgets('lists the leftovers of a title with their size, previews '
      'their cleaning (#304)', (tester) async {
    const song = 'Artist/Album/Song';
    await pump(tester, [
      band(
        candidates: [
          ScanCandidate(
            root: song,
            title: song,
            versions: [_version('Versions/v1/v1.rpp')],
            issues: const Report({
              ReportKind.leftover: [
                ReportItem('$song/Drafting', '2048'),
                ReportItem('$song/x.reapeaks', '12'),
              ],
            }),
          ),
        ],
      ),
    ]);

    expect(find.text('Leftovers · 2'), findsOne);
    expect(find.text('  Drafting · 2.0 KB'), findsOne);
    expect(find.text('  x.reapeaks · 12 B'), findsOne);

    migration.plans = {
      song: (
        operations: const [
          CreateFolder('$song/Unsorted'),
          MoveFile(
            '$song/Drafting',
            '$song/Unsorted/Drafting',
            role: FileRole.leftover,
          ),
          RemoveFolder('$song/Empty'),
        ],
        blocked: const Report(),
      ),
    };
    await tester.tap(find.text('Fix…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(song));
    await tester.pumpAndSettle();
    expect(
      find.text('Move $song/Drafting → $song/Unsorted/Drafting'),
      findsOne,
    );
    expect(find.text('Remove the empty folder $song/Empty'), findsOne);
  });

  testWidgets('previews the plan of a title by version', (tester) async {
    await pump(tester, [
      band(candidates: [_composed]),
    ]);
    migration.plans = {
      'Jazz/Song': (
        operations: const [
          MoveFile('Jazz/loose.txt', 'Jazz/Song/Assets/loose.txt'),
          MoveFile(
            'Jazz/Song/a.rpp',
            'Jazz/Song/Versions/Take/a.rpp',
            version: 'Jazz/Song/a.rpp',
          ),
          RewriteProject('Jazz/Song/Versions/Take/a.rpp', {
            'x': 'y',
          }, version: 'Jazz/Song/a.rpp'),
        ],
        blocked: Report.grouped([
          ReportTitleGroup('Rock/_Unassigned/Song', const Report(), [
            ReportVersionGroup(
              'Jazz/Song/a.rpp',
              'Take',
              owner: 'Alice',
              status: 'final',
              folder: 'Jazz/Song/Versions/Take',
            ),
            ReportVersionGroup(
              'Jazz/Song/b.rpp',
              'Other',
              report: Report({
                ReportKind.missingMedia: [
                  ReportItem('Jazz/Song/b.rpp', 'gone.wav'),
                ],
              }),
            ),
            ReportVersionGroup('Jazz/Song/c.rpp', 'Same', folder: 'Jazz/Song'),
            ReportVersionGroup(
              'Jazz/Song/d.rpp',
              'Broken',
              report: Report({
                ReportKind.fixFailed: [ReportItem('Jazz/Song/d.rpp', 'bad')],
              }),
            ),
          ]),
        ]),
      ),
    };
    await tester.tap(find.text('Fix…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move Jazz/Song → Rock/_Unassigned/Song'));
    await tester.pumpAndSettle();

    // What belongs to no version, then one collapsed group per version.
    expect(
      find.text('Move Jazz/loose.txt → Jazz/Song/Assets/loose.txt'),
      findsOne,
    );
    expect(find.text('Take · Alice · final'), findsOne);
    expect(find.text('Folder: Jazz/Song/Versions/Take'), findsOne);
    expect(find.text('1 to move · 0 to copy · 1 project to rewrite'), findsOne);
    expect(find.text('Other'), findsOne);
    expect(find.text('Left as it is'), findsNWidgets(2));
    expect(find.text('Nothing to change'), findsOne);
    expect(find.text('Rewrite Jazz/Song/Versions/Take/a.rpp'), findsNothing);

    await tester.tap(find.text('Take · Alice · final'));
    await tester.pumpAndSettle();
    expect(
      find.text('Move Jazz/Song/a.rpp → Jazz/Song/Versions/Take/a.rpp'),
      findsOne,
    );
    expect(find.text('Rewrite Jazz/Song/Versions/Take/a.rpp'), findsOne);
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    expect(find.textContaining('gone.wav'), findsOne);
  });

  testWidgets('shows the progress of the preview: step and projects read', (
    tester,
  ) async {
    await pump(tester, [
      band(candidates: [_composed, _copy]),
    ]);
    // Reading the projects of the second fix.
    migration
      ..hold = Completer<void>()
      ..progress = const [
        (
          step: TaskStep.read,
          index: 2,
          total: 2,
          subject: 'Artist/Album/Copy',
          done: 3,
          known: 4,
        ),
      ];
    await tester.tap(find.text('Fix…'));
    // Built, told, rebuilt.
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }

    expect(find.byType(StepProgress), findsOne);
    expect(
      find.text('Reading the projects of fix 2 of 2: Artist/Album/Copy'),
      findsOne,
    );
    expect(find.text('3 / 4 projects'), findsOne);
    expect(find.text(' 75%'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Planning: the meter sweeps, then the plans come.
    migration
      ..hold = Completer<void>()
      ..progress = const [
        (
          step: TaskStep.plan,
          index: 1,
          total: 2,
          subject: 'Rock/_Unassigned/Song',
          done: null,
          known: null,
        ),
      ];
    await tester.tap(find.text('Fix…'));
    // Built, told, rebuilt.
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
    expect(
      find.text('Planning the media of fix 1 of 2: Rock/_Unassigned/Song'),
      findsOne,
    );
    expect(find.text('---'), findsOne);
    migration.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(StepProgress), findsNothing);
    expect(find.text('Preview: what will be done'), findsOne);
  });

  testWidgets('moves a project to the title the user names', (tester) async {
    await pump(tester, [
      band(
        candidates: [_composed],
        titles: [_indexed(_band, 'Artist/Album/Song')],
      ),
    ]);
    await tester.tap(find.byTooltip('Move this project…').last);
    await tester.pumpAndSettle();
    expect(find.text('Move mix.rpp'), findsOne);
    FilledButton move() =>
        tester.widget(find.widgetWithText(FilledButton, 'Fix…').last);
    expect(move().onPressed, isNull);

    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), 'Art');
    await tester.pumpAndSettle();
    // Suggested from the indexed titles.
    expect(find.text('Artist'), findsWidgets);
    expect(find.text('This level will be created'), findsOne);
    await tester.enterText(fields.at(0), 'Artist');
    await tester.enterText(fields.at(2), 'New song');
    await tester.pumpAndSettle();
    expect(find.text('This level will be created'), findsOne);
    await tester.tap(find.widgetWithText(FilledButton, 'Fix…').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix 1 item').last);
    await tester.pumpAndSettle();

    expect('${migration.fixed.single.$2.single}', '''
moveProject Jazz/Song/mix.rpp -> Artist/_Unassigned/New song
  Jazz/Song/mix.rpp -> mix, mix''');

    // Cancelled: nothing moved.
    await tester.tap(find.byTooltip('Move this project…').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(migration.fixed, hasLength(1));
  });

  testWidgets('moves a project with the common status of its card', (
    tester,
  ) async {
    await pump(tester, [
      band(
        candidates: [_composed],
        titles: [_indexed(_band, 'Artist/Album/Song')],
      ),
    ]);
    await pick(tester, find.text('No status').first, 'Mixing');
    await tester.tap(find.byTooltip('Move this project…').last);
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(0), 'Artist');
    await tester.enterText(fields.at(2), 'New song');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Fix…').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix 1 item').last);
    await tester.pumpAndSettle();
    expect(migration.fixed.single.$2.single.versions.single.status, 'mixing');
  });

  testWidgets('editing a version does not store the common status', (
    tester,
  ) async {
    await pump(tester, [
      band(candidates: [_composed]),
    ]);
    await pick(tester, find.text('No status').first, 'Mixing');
    await tester.enterText(field('Label').first, 'Take one');
    await tester.pumpAndSettle();

    // Back to one status per version: none was given to the versions.
    await tester.tap(find.text('Same status for every version').first);
    await tester.pumpAndSettle();
    await fixAll(tester, 'Fix 1 item');

    expect(
      [for (final v in migration.fixed.single.$2.single.versions) v.status],
      [null, null],
    );
  });

  testWidgets('shows no move for an attach', (tester) async {
    await pump(tester, [
      band(candidates: [_copyHigh]),
    ]);
    expect(
      find.text('Attach the versions to the title Artist/Album/Song'),
      findsOne,
    );
    expect(find.textContaining('Move Jazz/Copy'), findsNothing);
  });

  testWidgets('a card back after a rescan has no old choice', (tester) async {
    await pump(tester, [
      band(candidates: [_copy]),
    ]);
    await tester.tap(forceSwitch());
    await tester.pumpAndSettle();
    toSort.rescan([band()]);
    await tester.pumpAndSettle();
    toSort.rescan([
      band(candidates: [_copy]),
    ]);
    await tester.pumpAndSettle();
    await fixAll(tester, 'Fix 1 item');
    expect(migration.fixed.single.$2.single.force, isFalse);
  });

  testWidgets('attaches the files outside any title, lists the others', (
    tester,
  ) async {
    await pump(tester, [
      band(
        titles: [_indexed(_band, 'Artist/Album/Song')],
        issues: const Report({
          ReportKind.fileOutsideTitle: [ReportItem('Artist/cover.jpg')],
          ReportKind.outsideLayout: [ReportItem('Odd')],
        }),
        orphanNodes: ['Old/.node.json'],
        corrupted: ['A/bad.rpp'],
      ),
    ]);

    expect(find.text('FILES OUTSIDE ANY TITLE · 2'), findsOne);
    expect(find.text('cover.jpg'), findsOne);
    expect(find.text('.node.json'), findsOne);
    expect(find.text('UNREADABLE FILES · 1'), findsOne);
    expect(find.text('bad.rpp'), findsOne);
    expect(find.text('TO SORT · 1'), findsOne);
    expect(find.text('Odd'), findsOne);
    expect(find.text('Select all'), findsNothing);

    Finder attach() => find.widgetWithText(OutlinedButton, 'Attach');
    final title = find.byType(TextField).first;
    await tester.enterText(title, 'Nowhere');
    await tester.pumpAndSettle();
    expect(find.text('Not a title of this library'), findsOne);
    expect(tester.widget<OutlinedButton>(attach().first).onPressed, isNull);
    await tester.enterText(title, 'artist/album/song');
    await tester.pumpAndSettle();
    await tester.tap(attach().first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix 1 item').last);
    await tester.pumpAndSettle();

    expect(
      '${migration.fixed.single.$2.single}',
      'attachFile Artist/cover.jpg -> Artist/Album/Song',
    );
  });

  testWidgets('lists once the items of the same kind and path (#234)', (
    tester,
  ) async {
    await pump(tester, [
      band(
        issues: const Report({
          ReportKind.outsideLayout: [
            ReportItem('Odd'),
            ReportItem('Odd', 'again'),
          ],
        }),
      ),
    ]);

    expect(find.text('TO SORT · 1'), findsOne);
    expect(find.text('Odd'), findsOne);
  });

  /// The repository of a collab library created by Alice.
  ToSortLibrary repository({
    bool ready = false,
    MemberId? createdBy = const MemberId('alice'),
  }) => (
    entry: _collab,
    source: RootKind.repository,
    library: Library(
      id: _collab.id,
      mode: LibraryMode.collab,
      layout: Layout.classic(),
      collab: CollabSettings(
        groupId: GroupId('G'),
        createdBy: createdBy,
        ready: ready,
      ),
      members: const [_alice],
    ),
    scan: ScanResult(candidates: [_copy]),
  );

  group('end of the organization', () {
    testWidgets('is offered to the creator until the library is ready', (
      tester,
    ) async {
      await pump(tester, [repository()], me: _alice.id);
      expect(find.text('Finish the organization…'), findsOne);
      // The fixes are offered.
      expect(find.text('Fix…'), findsOne);
      expect(find.text('Only Alice can organize this folder.'), findsNothing);

      toSort.rescan([repository(ready: true)]);
      await tester.pumpAndSettle();
      expect(find.text('Finish the organization…'), findsNothing);
      expect(find.text('Fix…'), findsOne);
    });

    testWidgets('asks to confirm, then finishes', (tester) async {
      await pump(tester, [repository()], me: _alice.id);
      await tester.tap(find.text('Finish the organization…'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The members will be able to join'), findsOne);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(catalog.finished, isEmpty);

      await tester.tap(find.text('Finish the organization…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish').last);
      await tester.pumpAndSettle();
      expect(catalog.finished, [_collab.id]);
    });

    testWidgets('is refused with its reason', (tester) async {
      await pump(tester, [repository()], me: _alice.id);
      Future<void> finish() async {
        await tester.tap(find.text('Finish the organization…'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Finish').last);
        await tester.pumpAndSettle();
      }

      catalog.refusal = const FinishRefused(FinishProblem.fixToUndo);
      await finish();
      expect(
        container
            .read(tasksProvider)
            .map((t) => t.label(lookupAppLocalizations(const Locale('en')))),
        contains(
          'A fix is left to undo: undo it before finishing the organization.',
        ),
      );

      catalog.refusal = const FinishRefused(FinishProblem.inventoryIncomplete);
      await finish();

      catalog.refusal = const FinishRefused(
        FinishProblem.inventoryGap,
        Report({
          ReportKind.fileLost: [ReportItem('Song/v1.rpp', 'missing')],
        }),
      );
      await finish();
      expect(find.text('Inventory check: files missing or changed'), findsOne);
      expect(catalog.finished, isEmpty);
    });

    testWidgets('is silent when the task is cancelled', (tester) async {
      await pump(tester, [repository()], me: _alice.id);
      catalog.cancelled = true;
      await tester.tap(find.text('Finish the organization…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish').last);
      await tester.pumpAndSettle();
      expect(container.read(tasksProvider), isEmpty);
      expect(catalog.finished, isEmpty);
    });

    testWidgets('a library without creator is open to every member', (
      tester,
    ) async {
      await pump(tester, [repository(createdBy: null)]);
      expect(find.text('Finish the organization…'), findsOne);
      expect(find.text('Fix…'), findsOne);
    });

    testWidgets('leaves the repository read only to another member', (
      tester,
    ) async {
      await pump(tester, [repository()]);
      expect(find.text('Only Alice can organize this folder.'), findsOne);
      expect(find.text('Finish the organization…'), findsNothing);
      expect(find.text('Fix…'), findsNothing);
      // Still listed, but nothing can be selected.
      expect(find.text('Copy'), findsOne);
      await tester.tap(find.byType(CheckRow).first, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('0 selected'), findsNothing);
    });
  });
}
