// coverage:ignore-file
// Probe of the showcase (#229): frame times while a control is dragged, and
// what grows over a long session of use. Not a budgeted benchmark: it prints
// the figures. Run in profile mode (debug timings never count):
//   flutter drive --profile -d windows --driver=test_driver/perf_driver.dart
//     --target=integration_test/perf/showcase_probe_test.dart
//     --dart-define=PROBE=progress|size|sample|session|theme
//     [--dart-define=ROUNDS=<n>] [--dart-define=CHANGES=<n>]
//     [--dart-define=RAPID=true]
// `session` repeats a mix of interactions (hover, scrolling, clicks, language,
// theme and accent changes) and prints the memory and the pending tickers of
// each round, with the live instances of the theme classes.
// `theme` (#231) makes CHANGES theme changes in a row (dark / light and
// accents, by turns) and prints the frame times of each one, the animations
// still running once settled, and the live instances of the theme classes
// (allocation profile of the VM service, after a garbage collection).

import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/main_showcase.dart';
import 'package:vm_service/vm_service_io.dart';
import 'package:vm_service/utils.dart';

const _probe = String.fromEnvironment('PROBE', defaultValue: 'progress');
const _rounds = int.fromEnvironment('ROUNDS', defaultValue: 6);
const _changes = int.fromEnvironment('CHANGES', defaultValue: 50);
// `theme` only: a change every 100 ms, before the previous one has settled;
// the frame times are those of the whole run, the live instances are counted
// every 10 changes without waiting.
const _rapid = bool.fromEnvironment('RAPID');

double _ms(Duration d) => d.inMicroseconds / 1000;

double _percentile(List<double> values, double fraction) {
  if (values.isEmpty) return 0;
  final sorted = [...values]..sort();
  return sorted[(fraction * sorted.length).ceil().clamp(1, sorted.length) - 1];
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('showcase probe $_probe', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: showcaseOverrides(),
        child: const UiShowcaseApp(),
      ),
    );
    await tester.pump(const Duration(seconds: 2));

    var timings = <FrameTiming>[];
    void onTimings(List<FrameTiming> t) => timings.addAll(t);
    binding.addTimingsCallback(onTimings);
    addTearDown(() => binding.removeTimingsCallback(onTimings));

    Future<void> settle() async {
      // The timings reach the callback some time after their frames.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 2)),
      );
      await tester.pump();
    }

    // The sliders are told apart by their value or their range at the start,
    // then followed by their element, whatever their value becomes.
    Finder fixed(Finder finder) {
      final element = finder.evaluate().first;
      return find.byElementPredicate((e) => e == element);
    }

    // Visit every section first (the list builds them as they come near the
    // viewport and keeps them): the figures are those of the whole page.
    final list = find.byType(Scrollable).first;
    for (var i = 0; i < 60; i++) {
      await tester.drag(list, const Offset(0, -900), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.drag(list, const Offset(0, 90000), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 500));

    final progress = fixed(
      find.byWidgetPredicate(
        (w) => w is Slider && w.min == 0 && (w.value - 0.65).abs() < 1e-9,
      ),
    );
    final size = fixed(
      find.byWidgetPredicate((w) => w is Slider && w.min == 0.75),
    );

    // The sample slider is far down the page, which builds its sections as
    // they come near the viewport: scroll to it first.
    Future<Finder> sample() async {
      final label = find.textContaining('SLIDER AND SEGMENTEDBUTTON');
      // Jumps of the page itself: a drag would land on the lists of the
      // specimens, which scroll on their own.
      final page = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      page.jumpTo(0);
      await tester.pump();
      while (label.evaluate().isEmpty && page.pixels < page.maxScrollExtent) {
        page.jumpTo(page.pixels + 500);
        await tester.pump();
      }
      await tester.ensureVisible(label);
      await tester.pump();
      return find
          .descendant(
            of: find.ancestor(of: label, matching: find.byType(SizedBox)).first,
            matching: find.byType(Slider),
          )
          .first;
    }

    Future<void> drag(Finder slider) async {
      final center = tester.getCenter(slider);
      final width = tester.getSize(slider).width - 40;
      final gesture = await tester.startGesture(
        Offset(center.dx - width / 2, center.dy),
      );
      for (var pass = 0; pass < 3; pass++) {
        for (var i = 0; i <= 40; i++) {
          final f = pass.isEven ? i / 40 : 1 - i / 40;
          await gesture.moveTo(
            Offset(center.dx - width / 2 + width * f, center.dy),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
      }
      await gesture.up();
    }

    Future<void> tapText(String text) async {
      final finder = find.text(text).first;
      await tester.tap(finder, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 100));
    }

    Future<void> session() async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      final scroll = find.byType(Scrollable).first;
      for (var step = 0; step < 6; step++) {
        await tester.drag(scroll, const Offset(0, -700), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 100));
        for (var x = 100.0; x < 1200; x += 150) {
          await mouse.moveTo(Offset(x, 300 + 80 * (step % 3)));
          await tester.pump(const Duration(milliseconds: 16));
        }
      }
      await tester.drag(scroll, const Offset(0, 4200), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 100));
      await tapText('EN');
      await tapText('FR');
      await tester.tap(find.byTooltip('Light / dark'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip('Light / dark'));
      await tester.pump(const Duration(milliseconds: 300));
      for (final accent in ['Orange', 'Teal', 'Violet', 'Neutral']) {
        await tapText(accent);
      }
      await drag(progress);
      await drag(await sample());
      await mouse.removePointer();
    }

    // Live instances of the theme classes, after a garbage collection.
    final info = await developer.Service.getInfo();
    final vm = await vmServiceConnectUri(
      convertToWebSocketUrl(serviceProtocolUrl: info.serverUri!).toString(),
    );
    final isolateId = developer.Service.getIsolateId(Isolate.current)!;
    Future<String> live() async {
      final profile = await vm.getAllocationProfile(isolateId, gc: true);
      int count(String name) => profile.members!
          .where((m) => m.classRef?.name == name)
          .fold(0, (sum, m) => sum + (m.instancesCurrent ?? 0));
      return [
        '_LerpProperties',
        'ThemeData',
        'ButtonStyle',
        'TextStyle',
        'Color',
      ].map((name) => '$name=${count(name)}').join(' ');
    }

    addTearDown(vm.dispose);

    if (_probe == 'theme') {
      // Theme animations still running: the AnimatedTheme of the app and
      // those of the buttons.
      int animating() => find
          .byType(AnimatedTheme)
          .evaluate()
          .map((e) => (e as StatefulElement).state)
          .whereType<ImplicitlyAnimatedWidgetState>()
          // ignore: invalid_use_of_protected_member
          .where((s) => s.controller.isAnimating)
          .length;

      // ignore: avoid_print
      print(
        'PROBE theme start animatedThemes='
        '${find.byType(AnimatedTheme).evaluate().length} '
        'tickers=${tester.binding.transientCallbackCount} ${await live()}',
      );
      const accents = ['Orange', 'Teal', 'Violet', 'Neutral'];
      await settle();
      timings = [];
      for (var n = 1; n <= _changes; n++) {
        if (!_rapid) {
          await settle();
          timings = [];
        }
        await tester.tap(
          n.isOdd
              ? find.byTooltip('Light / dark')
              : find.text(accents[(n ~/ 2) % accents.length]).first,
          warnIfMissed: false,
        );
        var during = 0;
        for (var i = 0; i < (_rapid ? 6 : 40); i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (i == 5) during = animating();
        }
        if (_rapid && n % 10 != 0) continue;
        if (!_rapid || n == _changes) await settle();
        final build = timings.map((t) => _ms(t.buildDuration)).toList();
        final raster = timings.map((t) => _ms(t.rasterDuration)).toList();
        double sum(List<double> v) => v.fold(0, (a, b) => a + b);
        final memory = n == 1 || n % 10 == 0 ? ' ${await live()}' : '';
        // ignore: avoid_print
        print(
          'PROBE theme change=$n frames=${timings.length} '
          'buildSum=${sum(build).toStringAsFixed(1)} '
          'buildP90=${_percentile(build, .9).toStringAsFixed(1)} '
          'buildMax=${_percentile(build, 1).toStringAsFixed(1)} '
          'rasterSum=${sum(raster).toStringAsFixed(1)} '
          'animatingDuring=$during animatingAfter=${animating()} '
          'tickers=${tester.binding.transientCallbackCount} '
          'rssMB=${(ProcessInfo.currentRss / 1048576).toStringAsFixed(0)}'
          '$memory',
        );
      }
      return;
    }

    for (var round = 0; round < _rounds; round++) {
      timings = [];
      if (_probe == 'session') {
        await session();
      } else {
        await drag(switch (_probe) {
          'size' => size,
          'sample' => await sample(),
          _ => progress,
        });
      }
      await settle();
      final frames = timings
          .map(
            (t) => _ms(
              t.buildDuration > t.rasterDuration
                  ? t.buildDuration
                  : t.rasterDuration,
            ),
          )
          .toList();
      final build = timings.map((t) => _ms(t.buildDuration)).toList();
      // ignore: avoid_print
      print(
        'PROBE $_probe round=$round frames=${frames.length} '
        'p50=${_percentile(frames, .5).toStringAsFixed(1)} '
        'p90=${_percentile(frames, .9).toStringAsFixed(1)} '
        'max=${_percentile(frames, 1).toStringAsFixed(1)} '
        'buildP90=${_percentile(build, .9).toStringAsFixed(1)} '
        'tickers=${tester.binding.transientCallbackCount} '
        'rssMB=${(ProcessInfo.currentRss / 1048576).toStringAsFixed(0)}'
        '${_probe == 'session' ? ' ${await live()}' : ''}',
      );
    }
  });
}
