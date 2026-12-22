import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/source_file.dart';
import 'package:test/test.dart';

void main() {
  test('the files of lib, test and integration_test are checked', () {
    for (final path in [
      'packages/domain/lib/a.dart',
      'packages/domain/test/a_test.dart',
      'apps/desktop/lib/ui/a.dart',
      'apps/desktop/test/a_test.dart',
      'apps/desktop/integration_test/a_test.dart',
    ]) {
      expect(isCheckedPath(path), isTrue, reason: path);
    }
  });

  test('other folders, other files and generated files are not', () {
    for (final path in [
      'tool/coverage.dart',
      'packages/lints/bin/check_architecture.dart',
      'apps/desktop/test_driver/a.dart',
      'packages/domain/lib/a.txt',
      'packages/domain/lib/a.g.dart',
      'apps/desktop/integration_test/batch.g.dart',
      'apps/desktop/lib/l10n/app_localizations.dart',
      'apps/desktop/lib/l10n/app_localizations_fr.dart',
    ]) {
      expect(isCheckedPath(path), isFalse, reason: path);
    }
  });

  test('a file knows its package, its kind and its place in the app', () {
    final ui = parseSource('apps/desktop/lib/ui/a.dart', '');
    expect(ui.package, 'app');
    expect(ui.isTest, isFalse);
    expect(ui.appLib, 'ui/a.dart');
    expect(ui.inUi, isTrue);

    final test = parseSource('apps/desktop/integration_test/a_test.dart', '');
    expect(test.isTest, isTrue);
    expect(test.appLib, isNull);
    expect(test.inUi, isFalse);

    final package = parseSource('packages/rpp/test/a_test.dart', '');
    expect(package.package, 'rpp');
    expect(package.isTest, isTrue);
    expect(package.appLib, isNull);
  });

  test('a violation reads as file, line, check, symbol, value and limit', () {
    final file = parseSource('packages/rpp/lib/a.dart', '\nvoid f() {}\n');
    final violation = file.at(
      file.unit.declarations.single,
      'function-lines',
      'f',
      value: 60,
      limit: 50,
    );
    expect(
      violation.toString(),
      'packages/rpp/lib/a.dart:2  function-lines  f  value 60 (limit 50)',
    );
    expect(
      file.at(file.unit, 'file-lines', '').toString(),
      'packages/rpp/lib/a.dart:1  file-lines  value 1 (limit 0)',
    );
  });
}
