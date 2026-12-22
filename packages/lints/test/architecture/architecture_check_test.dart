import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:test/test.dart';

void main() {
  test('every check runs on every file, sorted by file and line', () {
    final violations = checkFiles([
      parseSource(
        'apps/desktop/lib/ui/b/a.dart',
        "import 'dart:io';\n"
            'void f() { g().then(h); }\n'
            'class MoveDialog { void m() => moveProvider; }',
      ),
      parseSource(
        'apps/desktop/lib/state/services/moves.dart',
        'final moveProvider = Provider(f);',
      ),
      parseSource('packages/domain/lib/a.dart', 'var a = 1;'),
    ]);
    expect(
      [for (final v in violations) '${v.path}:${v.line} ${v.check}'],
      [
        'apps/desktop/lib/ui/b/a.dart:1 layer-import',
        'apps/desktop/lib/ui/b/a.dart:2 ui-then',
        'apps/desktop/lib/ui/b/a.dart:3 ui-dialog-service',
      ],
    );
  });

  test('a file that does not compile is still parsed', () {
    final file = parseSource('packages/domain/lib/a.dart', 'void f( {');
    expect(file.unit.declarations, isNotEmpty);
  });
}
