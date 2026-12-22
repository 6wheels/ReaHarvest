import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/usage_checks.dart';
import 'package:test/test.dart';

const _ui = 'apps/desktop/lib/ui/library/a.dart';

/// The breaches of [code] in the file at [path], as `check symbol`.
List<String> _found(String code, {String path = _ui}) => [
  for (final v in checkUsages(parseSource(path, code)))
    '${v.check} ${v.symbol}',
];

void main() {
  group('adapter-construction', () {
    test('a construction or a tear-off outside main.dart fails', () {
      for (final code in [
        'final s = MountedFolderStorage(root);',
        'final s = new MountedFolderStorage(root);',
        'final s = MountedFolderStorage.named(root);',
        'final s = MountedFolderStorage.new;',
        'class C { void m() { MountedFolderStorage(root); } }',
      ]) {
        expect(_found(code, path: 'packages/index/lib/a.dart'), [
          code.startsWith('class')
              ? 'adapter-construction C.m'
              : 'adapter-construction s',
        ], reason: code);
      }
    });

    test('a type annotation is not a construction', () {
      expect(
        _found(
          'void f(MountedFolderStorage s) {}',
          path: 'packages/index/lib/a.dart',
        ),
        isEmpty,
      );
    });

    test('main.dart and the tests may construct it', () {
      const code = 'final s = MountedFolderStorage(root);';
      expect(_found(code, path: appEntryPoint), isEmpty);
      expect(_found(code, path: 'packages/index/test/a_test.dart'), isEmpty);
      expect(
        _found(code, path: 'apps/desktop/integration_test/a.dart'),
        isEmpty,
      );
    });
  });

  group('ui-platform', () {
    test('Process, Platform and exit stay out of ui', () {
      expect(
        _found('void f() { Process.run(a); if (Platform.isWindows) exit(1); }'),
        ['ui-platform f', 'ui-platform f', 'ui-platform f'],
      );
      expect(_found('Process? p;'), ['ui-platform p']);
      expect(_found('void f() { x.exit(); }'), isEmpty);
      expect(
        _found('void f() { exit(1); }', path: 'apps/desktop/lib/a.dart'),
        isEmpty,
      );
    });
  });

  group('ui-error-hooks', () {
    test('the error hooks are assigned in main.dart only', () {
      const code =
          'void f() { FlutterError.onError = g; '
          'PlatformDispatcher.instance.onError = h; '
          'WidgetsBinding.instance.platformDispatcher.onError = h; }';
      expect(_found(code, path: 'apps/desktop/lib/logs.dart'), [
        'ui-error-hooks f',
        'ui-error-hooks f',
        'ui-error-hooks f',
      ]);
      expect(_found(code, path: appEntryPoint), isEmpty);
      expect(_found(code, path: 'packages/a/lib/a.dart'), isEmpty);
    });

    test('other assignments are not hooks', () {
      expect(
        _found(
          'void f() { x.onError = g; FlutterError.other = g; a = b; }',
          path: 'apps/desktop/lib/logs.dart',
        ),
        isEmpty,
      );
    });
  });

  group('ui-rule-in-widget', () {
    test('permission names and the collab mode stay out of ui', () {
      expect(
        _found(
          'void f() { a.isReadOnly; b(isFreeTree: 1); c.createdBy; '
          'd == LibraryMode.collab; e == x.LibraryMode.collab; }',
        ),
        [
          'ui-rule-in-widget f',
          'ui-rule-in-widget f',
          'ui-rule-in-widget f',
          'ui-rule-in-widget f',
          'ui-rule-in-widget f',
        ],
      );
      expect(_found('void f() { LibraryMode.local; }'), isEmpty);
    });
  });

  group('ui-stateful-builder', () {
    test('no StatefulBuilder in ui', () {
      expect(_found('final w = StatefulBuilder(builder: b);'), [
        'ui-stateful-builder w',
      ]);
      expect(
        _found(
          'final w = StatefulBuilder(builder: b);',
          path: 'apps/desktop/lib/a.dart',
        ),
        isEmpty,
      );
    });
  });

  group('ui-text-metrics', () {
    test('TextPainter is built in the text metrics helper only', () {
      const code = 'final p = TextPainter(text: t);';
      expect(_found(code), ['ui-text-metrics p']);
      expect(_found(code, path: 'apps/desktop/lib/theme/a.dart'), [
        'ui-text-metrics p',
      ]);
      expect(
        _found(code, path: 'apps/desktop/lib/$textMetricsHelper'),
        isEmpty,
      );
      expect(_found(code, path: 'packages/a/lib/a.dart'), isEmpty);
    });
  });

  group('ui-then', () {
    test('no .then( in ui', () {
      expect(_found('void f() { g().then((_) {}); }'), ['ui-then f']);
      expect(_found('void f() { then(); }'), isEmpty);
    });
  });

  group('ui-blur', () {
    test('blurs live in the kit and the theme', () {
      const code =
          'final a = BackdropFilter(filter: ImageFilter.blur()); '
          'final b = ui.ImageFilter.blur();';
      expect(_found(code), ['ui-blur a', 'ui-blur a', 'ui-blur b']);
      expect(_found(code, path: 'apps/desktop/lib/ui/kit/a.dart'), isEmpty);
      expect(_found(code, path: 'apps/desktop/lib/theme/a.dart'), isEmpty);
      expect(_found('final c = x.blur();'), isEmpty);
    });
  });

  group('ui-theme-read', () {
    test('textTheme and colorScheme are read in the kit and theme only', () {
      const code =
          'void f() { Theme.of(context).textTheme; '
          'Theme.of(context).colorScheme; Theme.of(context).cardColor; '
          'x.of(context).textTheme; }';
      expect(_found(code), ['ui-theme-read f', 'ui-theme-read f']);
      expect(_found(code, path: 'apps/desktop/lib/main_showcase.dart'), [
        'ui-theme-read f',
        'ui-theme-read f',
      ]);
      expect(_found(code, path: 'apps/desktop/lib/ui/kit/a.dart'), isEmpty);
      expect(_found(code, path: 'apps/desktop/lib/theme/a.dart'), isEmpty);
    });

    test('a cascade has no target to read', () {
      expect(_found('void f() { x..textTheme; }'), isEmpty);
    });
  });

  test('no rule applies outside the app and the core lib', () {
    expect(
      _found('void f() { g().then(h); }', path: 'packages/a/test/a_test.dart'),
      isEmpty,
    );
  });
}
