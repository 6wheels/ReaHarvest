import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/import_checks.dart';
import 'package:test/test.dart';

/// The checks broken by importing [uri] from the file at [path], as
/// `check uri` (symbol); an export breaks the same ones.
List<String> _broken(String path, String uri) {
  final imports = checkImports(parseSource(path, "import '$uri';"));
  final exports = checkImports(parseSource(path, "export '$uri';"));
  expect(
    [for (final v in exports) v.check],
    [for (final v in imports) v.check],
  );
  return [for (final v in imports) '${v.check} ${v.symbol}'];
}

const _app = 'apps/desktop/lib';

void main() {
  group('layer-import', () {
    test('a package imports the packages of its column only', () {
      const allowed = {
        'domain': <String>[],
        'rpp': <String>[],
        'library': ['domain'],
        'reaper': ['rpp'],
        'repository': ['domain', 'rpp'],
        'index': ['domain', 'repository'],
        'lints': <String>[],
      };
      const all = ['domain', 'rpp', 'library', 'reaper', 'repository', 'index'];
      for (final MapEntry(key: package, value: mayImport) in allowed.entries) {
        for (final other in all) {
          final uri = 'package:reaharvest_$other/reaharvest_$other.dart';
          final ok = other == package || mayImport.contains(other);
          expect(
            _broken('packages/$package/lib/a.dart', uri),
            ok ? isEmpty : ['layer-import $uri'],
            reason: '$package → $other',
          );
        }
      }
    });

    test('a new package imports no other package', () {
      expect(
        _broken('packages/new/lib/a.dart', 'package:reaharvest_rpp/a.dart'),
        ['layer-import package:reaharvest_rpp/a.dart'],
      );
    });

    test('no package imports Flutter', () {
      for (final uri in [
        'package:flutter/widgets.dart',
        'package:material_ui/material_ui.dart',
        'package:cupertino_ui/cupertino_ui.dart',
        'dart:ui',
      ]) {
        expect(_broken('packages/index/lib/a.dart', uri), [
          'layer-import $uri',
        ]);
      }
    });

    test('dart:io and dart:isolate stay out of domain, rpp and ui', () {
      for (final path in [
        'packages/domain/lib/a.dart',
        'packages/rpp/lib/a.dart',
        '$_app/ui/a.dart',
      ]) {
        expect(_broken(path, 'dart:io'), ['layer-import dart:io']);
        expect(_broken(path, 'dart:isolate'), ['layer-import dart:isolate']);
        expect(_broken(path, 'dart:async'), isEmpty);
      }
      expect(_broken('packages/repository/lib/a.dart', 'dart:io'), isEmpty);
      expect(_broken('$_app/state/a.dart', 'dart:io'), isEmpty);
    });

    test('the index stays out of ui', () {
      const uri = 'package:reaharvest_index/reaharvest_index.dart';
      expect(_broken('$_app/ui/a.dart', uri), ['layer-import $uri']);
      expect(_broken('$_app/state/a.dart', uri), isEmpty);
    });

    test('the app imports every package, third parties are not checked', () {
      expect(
        _broken('$_app/a.dart', 'package:reaharvest_index/a.dart'),
        isEmpty,
      );
      expect(
        _broken('packages/rpp/lib/a.dart', 'package:path/path.dart'),
        isEmpty,
      );
      expect(_broken('packages/rpp/lib/a.dart', 'b.dart'), isEmpty);
    });

    test('test files are not checked', () {
      const uri = 'package:reaharvest_index/a.dart';
      expect(_broken('packages/domain/test/a_test.dart', uri), isEmpty);
      expect(_broken('apps/desktop/test/ui/a_test.dart', 'dart:io'), isEmpty);
    });
  });

  group('ui-import', () {
    test('ui imports the shared folders, domain, l10n and its feature', () {
      for (final uri in [
        'package:reaharvest_domain/reaharvest_domain.dart',
        'package:reaharvest/state/views/titles.dart',
        '../../state/views/titles.dart',
        '../kit/kit.dart',
        '../common/labels.dart',
        '../shell/app_navigator.dart',
        '../../theme/tokens/colors.dart',
        '../../l10n/app_localizations.dart',
        '../routes.dart',
        'page.dart',
        './rows/row.dart',
        'package:flutter/widgets.dart',
        'package:flutter_riverpod/flutter_riverpod.dart',
        'dart:async',
      ]) {
        expect(_broken('$_app/ui/library/a.dart', uri), isEmpty, reason: uri);
      }
    });

    test('ui imports no other package nor app file', () {
      for (final uri in [
        'package:reaharvest_repository/reaharvest_repository.dart',
        'package:reaharvest_library/reaharvest_library.dart',
        '../../logs.dart',
        'package:reaharvest/app_window.dart',
      ]) {
        expect(_broken('$_app/ui/library/a.dart', uri), ['ui-import $uri']);
      }
    });

    test('a shared folder imports no feature folder', () {
      expect(_broken('$_app/ui/shell/a.dart', '../library/page.dart'), [
        'ui-import ../library/page.dart',
      ]);
    });

    test('ui/routes.dart imports every folder of ui', () {
      expect(_broken('$_app/ui/routes.dart', 'library/page.dart'), isEmpty);
      expect(_broken('$_app/ui/routes.dart', 'other.dart'), isEmpty);
      expect(_broken('$_app/ui/routes.dart', '../logs.dart'), [
        'ui-import ../logs.dart',
      ]);
    });

    test('another file at the root of ui has no such exemption', () {
      expect(_broken('$_app/ui/other.dart', 'library/page.dart'), [
        'ui-import library/page.dart',
      ]);
      expect(_broken('$_app/ui/library/a.dart', '../other.dart'), [
        'ui-import ../other.dart',
      ]);
    });

    test('the kit is left to ui-kit-import', () {
      expect(_broken('$_app/ui/kit/a.dart', '../../state/a.dart'), [
        'ui-kit-import ../../state/a.dart',
      ]);
    });
  });

  group('ui-feature-import', () {
    test('a feature folder imports no other feature folder', () {
      expect(_broken('$_app/ui/library/a.dart', '../to_sort/page.dart'), [
        'ui-feature-import ../to_sort/page.dart',
      ]);
      expect(
        _broken(
          '$_app/ui/library/a.dart',
          'package:reaharvest/ui/to_sort/b.dart',
        ),
        ['ui-feature-import package:reaharvest/ui/to_sort/b.dart'],
      );
    });

    test('shared folders and the root are not feature folders', () {
      expect(_broken('$_app/ui/kit/a.dart', '../library/page.dart'), [
        'ui-kit-import ../library/page.dart',
      ]);
      expect(_broken('$_app/ui/routes.dart', 'library/page.dart'), isEmpty);
    });
  });

  group('ui-kit-import', () {
    test('the kit imports Flutter, the theme and the kit only', () {
      for (final uri in [
        'package:flutter/widgets.dart',
        'package:material_ui/material_ui.dart',
        'dart:math',
        '../../theme/app_theme.dart',
        'led.dart',
      ]) {
        expect(_broken('$_app/ui/kit/a.dart', uri), isEmpty, reason: uri);
      }
      for (final uri in [
        '../../l10n/app_localizations.dart',
        '../common/labels.dart',
        'package:reaharvest_domain/reaharvest_domain.dart',
        'package:intl/intl.dart',
      ]) {
        expect(_broken('$_app/ui/kit/a.dart', uri), [
          'ui-kit-import $uri',
        ], reason: uri);
      }
    });
  });

  group('ui-theme-layout', () {
    test('a file of theme lives in tokens or material', () {
      final outside = checkImports(parseSource('$_app/theme/a.dart', ''));
      expect(
        [for (final v in outside) '${v.check}:${v.symbol}'],
        ['ui-theme-layout:'],
      );
      for (final folder in ['tokens', 'material']) {
        final file = parseSource('$_app/theme/$folder/a.dart', '');
        expect(checkImports(file), isEmpty);
      }
    });

    test('tokens import nothing of material', () {
      expect(_broken('$_app/theme/tokens/a.dart', '../material/b.dart'), [
        'ui-theme-layout ../material/b.dart',
      ]);
      expect(
        _broken('$_app/theme/material/a.dart', '../tokens/b.dart'),
        isEmpty,
      );
    });
  });

  group('ui-platform', () {
    test('path and window_manager stay out of ui', () {
      for (final uri in [
        'package:path/path.dart',
        'package:window_manager/window_manager.dart',
      ]) {
        expect(_broken('$_app/ui/a.dart', uri), ['ui-platform $uri']);
        expect(_broken('$_app/state/a.dart', uri), isEmpty);
      }
    });
  });

  test('a part directive is not an import', () {
    final file = parseSource('packages/domain/lib/a.dart', "part 'b.dart';");
    expect(checkImports(file), isEmpty);
  });
}
