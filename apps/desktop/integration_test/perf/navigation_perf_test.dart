// coverage:ignore-file
// Navigation of the app on the reference library (#232): the views, the title
// detail, the "To sort" page and the appearance settings, one frame summary
// per step, each compared with the budget of B4 (90 % of the frames < 16 ms,
// none > 50 ms), and the resident size after a series of sessions. Not a test
// of the app: it lives in a subfolder so that the coverage batches of
// tool/coverage.dart never take it, and it is run by hand, not in CI.
//   dart run tool/perf/make_library.dart <reference library folder>
//   flutter drive --profile -d windows --driver=test_driver/perf_driver.dart
//     --target=integration_test/perf/navigation_perf_test.dart
//     --dart-define=REAHARVEST_PERF_LIBRARY=<reference library folder>
//     (from apps/desktop; REAHARVEST_PERF_OUT=<file> receives the results)
//
// Memory baselines: RSS after launch is read once the app runs, before the
// library is added; RSS after start once the library is scanned, the growth
// is counted from it.
//
// When the library has fewer than 100 "To sort" items, the test writes
// misplaced projects into it, so run make_library.dart again before the
// other benchmarks.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:path/path.dart' as p;
import 'package:reaharvest/state/navigation.dart';
import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/ui/library/title_list.dart';
import 'package:reaharvest/ui/library/title_tree.dart';
import 'package:reaharvest/ui/title_detail/title_detail_page.dart';
import 'package:reaharvest/ui/to_sort/to_sort_page.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import '../harness.dart';
import 'perf_helpers.dart';

const _library = String.fromEnvironment('REAHARVEST_PERF_LIBRARY');

/// "To sort" items wanted at least in the library.
const _minToSort = 100;

/// Sessions run in a row for the memory measure.
const _sessions = 5;

/// Titles opened, and titles rescanned, in a session.
const _detailsOpened = 10;
const _titlesRescanned = 20;

/// Frame budget of B4 (docs/performance.md).
const _budgetP90 = 16.0;
const _budgetMax = 50.0;

double _megabytes(int bytes) => bytes / (1024 * 1024);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Navigation with a large library', (tester) async {
    expect(_library, isNotEmpty, reason: 'REAHARVEST_PERF_LIBRARY not set');
    final h = Harness();
    addTearDown(h.dispose);
    await h.writeSettings();
    await h.start(tester);
    await tapText(tester, 'Later');
    final recorder = FrameRecorder(binding, tester);
    addTearDown(recorder.dispose);
    final rssAfterLaunch = ProcessInfo.currentRss;

    /// Pumps frames until [future] completes.
    Future<void> pumpUntilDone(Future<void> future) async {
      var done = false;
      future.whenComplete(() => done = true).ignore();
      final end = DateTime.now().add(const Duration(minutes: 2));
      while (!done) {
        if (DateTime.now().isAfter(end)) fail('The scan did not end');
        await tester.pump(const Duration(milliseconds: 16));
      }
      await future;
    }

    // The library, scanned from nothing.
    final before = h.tasks.length;
    final adding = h.catalog.addLocal(
      folder: _library,
      displayName: 'Reference',
      layout: Layout.classic(),
    );
    final end = DateTime.now().add(const Duration(minutes: 2));
    while (h.tasks.length <= before || h.tasks.last.isRunning) {
      if (DateTime.now().isAfter(end)) fail('The scan did not end');
      await tester.pump(const Duration(milliseconds: 16));
    }
    await adding;
    await tester.pumpAndSettle();
    await tapText(tester, 'Close');
    final entry = h.settings.libraries.single;
    expect(h.container.read(titlesProvider), isNotEmpty);

    // Misplaced projects, built here, when the library has too few items to
    // sort: a project directly in a title folder.
    final int toSortNow = h.container.read(toSortCountProvider);
    final int missing = _minToSort - toSortNow;
    if (missing > 0) {
      final folders = [
        for (final artist in Directory(_library).listSync())
          if (artist is Directory)
            for (final album in artist.listSync())
              if (album is Directory)
                for (final title in album.listSync())
                  if (title is Directory) title.path,
      ]..sort();
      expect(folders.length, greaterThanOrEqualTo(missing));
      for (final folder in folders.take(missing)) {
        File(fixture('render.rpp')).copySync(p.join(folder, 'misplaced.rpp'));
      }
      await pumpUntilDone(h.scans.scan(entry));
      await tester.pumpAndSettle();
    }
    final titles = h.container.read(titlesProvider).length;
    final toSort = h.container.read(toSortCountProvider);
    expect(
      toSort,
      greaterThanOrEqualTo(_minToSort),
      reason: 'Too few items to sort',
    );

    BuildContext context() => tester.element(find.byType(Scaffold).first);
    final navigation = h.container.read(navigationProvider.notifier);
    final settings = h.container.read(settingsProvider.notifier);

    Future<void> setDisplay(DisplayMode mode) async {
      navigation.setDisplayMode(mode);
      await tester.pumpAndSettle();
    }

    Future<void> change(AppSettings Function(AppSettings) edit) async {
      await tester.runAsync(() => settings.change(edit));
      await tester.pumpAndSettle();
    }

    ScrollPosition scrollOf(Finder inside) => tester
        .state<ScrollableState>(
          find.descendant(of: inside, matching: find.byType(Scrollable)).first,
        )
        .position;

    /// Frames of each step, over every session.
    final steps = <String, List<double>>{};
    Future<void> step(String name, Future<void> Function() action) async {
      steps.putIfAbsent(name, () => []).addAll(await recorder.collect(action));
    }

    Future<void> session() async {
      await setDisplay(DisplayMode.cards);
      await step('Scroll cards', () async {
        await scrollThrough(tester, scrollOf(find.byType(GridView)));
      });
      scrollOf(find.byType(GridView)).jumpTo(0);

      await step('Switch to list', () => setDisplay(DisplayMode.list));
      await step('Scroll list', () async {
        await scrollThrough(tester, scrollOf(find.byType(TitleList)));
      });
      await step('Switch to tree', () => setDisplay(DisplayMode.tree));
      await step('Scroll tree', () async {
        await scrollThrough(tester, scrollOf(find.byType(TitleTree)));
      });
      await step('Switch to cards', () => setDisplay(DisplayMode.cards));

      final all = h.container.read(titlesProvider);
      await step('Open and close a title detail', () async {
        for (var i = 0; i < _detailsOpened; i++) {
          final id = all[i * all.length ~/ _detailsOpened].id;
          openTitleDetail(context(), id).ignore();
          await tester.pumpAndSettle();
          Navigator.of(context()).pop();
          await tester.pumpAndSettle();
        }
      });

      await step('Open To sort', () async {
        openToSort(context()).ignore();
        await tester.pumpAndSettle();
      });
      await step('Scroll To sort', () async {
        await scrollThrough(tester, scrollOf(find.byType(ToSortPage)));
      });
      scrollOf(find.byType(ToSortPage)).jumpTo(0);
      await tester.pumpAndSettle();
      await step('To sort during rescans', () async {
        for (var i = 0; i < _titlesRescanned; i++) {
          await pumpUntilDone(
            h.scans.rescanTitle(entry, all[i * all.length ~/ _titlesRescanned]),
          );
        }
        await tester.pumpAndSettle();
      });
      Navigator.of(context()).pop();
      await tester.pumpAndSettle();

      await step('Change theme', () async {
        await change((a) => a.copyWith(theme: ThemePreference.light));
        await change((a) => a.copyWith(theme: ThemePreference.dark));
      });
      await step('Change accent', () async {
        await change((a) => a.copyWith(accent: AccentPreference.teal));
        await change((a) => a.copyWith(accent: AccentPreference.violet));
      });
      await step('Change language', () async {
        await change((a) => a.copyWith(language: 'fr'));
        await change((a) => a.copyWith(language: 'en'));
      });
      await step('Change text size', () async {
        await change((a) => a.copyWith(textScale: 1.5));
        await change((a) => a.copyWith(textScale: 1.0));
      });
    }

    final rss = <String, double>{
      'RSS after launch (MB)': _megabytes(rssAfterLaunch),
      'RSS after start (MB)': _megabytes(ProcessInfo.currentRss),
    };
    for (var i = 1; i <= _sessions; i++) {
      await session();
      rss['RSS after session $i (MB)'] = _megabytes(ProcessInfo.currentRss);
    }

    final report = <String, double>{
      'Titles': titles.toDouble(),
      'To sort items': toSort.toDouble(),
      'Sessions': _sessions.toDouble(),
      ...rss,
      'RSS growth (MB)':
          rss['RSS after session $_sessions (MB)']! -
          rss['RSS after start (MB)']!,
    };
    for (final MapEntry(key: name, value: frames) in steps.entries) {
      expect(frames, isNotEmpty, reason: 'No frame for $name');
      final p90 = percentile(frames, 0.9);
      final worst = percentile(frames, 1);
      report['$name: frames'] = frames.length.toDouble();
      report['$name: p90'] = p90;
      report['$name: worst'] = worst;
      report['$name: within budget'] = p90 < _budgetP90 && worst <= _budgetMax
          ? 1
          : 0;
    }
    binding.reportData = report;
  });
}
