import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/size_checks.dart';
import 'package:reaharvest_lints/src/architecture/violation.dart';
import 'package:test/test.dart';

const _lib = 'packages/domain/lib/a.dart';
const _test = 'packages/domain/test/a_test.dart';

/// [count] statements, one per line.
String _lines(int count) => List.filled(count, '  a();').join('\n');

/// A function [name] of [lines] lines, signature and brace included.
String _function(String name, int lines) =>
    'void $name() {\n${_lines(lines - 2)}\n}';

List<String> _show(List<Violation> violations) => [
  for (final v in violations) '${v.symbol}:${v.line}:${v.value}:${v.limit}',
];

void main() {
  group('file-lines', () {
    test('a lib file over 400 physical lines fails', () {
      final file = parseSource(_lib, '${_lines(401)}\n');
      expect(_show(checkFileLines(file)), [':1:401:400']);
    });

    test('400 lines and a final line break pass', () {
      expect(checkFileLines(parseSource(_lib, '${_lines(400)}\n')), isEmpty);
      expect(checkFileLines(parseSource(_lib, _lines(400))), isEmpty);
    });

    test('a test file has 800 lines', () {
      expect(checkFileLines(parseSource(_test, _lines(800))), isEmpty);
      expect(_show(checkFileLines(parseSource(_test, _lines(801)))), [
        ':1:801:800',
      ]);
    });
  });

  group('function-lines', () {
    test('a function over 50 lines fails, from signature to brace', () {
      final file = parseSource(_lib, '${_function('f', 51)}\n');
      expect(_show(checkFunctionLines(file)), ['f:1:51:50']);
      expect(
        checkFunctionLines(parseSource(_lib, _function('f', 50))),
        isEmpty,
      );
    });

    test('the doc comment and the annotations are not counted', () {
      final code = '/// Doc.\n///\n@a\n@b\n${_function('f', 50)}';
      expect(checkFunctionLines(parseSource(_lib, code)), isEmpty);
      final longer = '/// Doc.\n@a\n${_function('f', 51)}';
      expect(_show(checkFunctionLines(parseSource(_lib, longer))), [
        'f:3:51:50',
      ]);
    });

    test('methods and constructors are measured with their class', () {
      final code =
          'class C {\n'
          '  C() {\n${_lines(49)}\n  }\n'
          '  C.named() {\n${_lines(49)}\n  }\n'
          '  ${_function('m', 51)}\n'
          '}\n'
          'extension on int {\n  ${_function('e', 51)}\n}\n';
      expect(
        [for (final v in checkFunctionLines(parseSource(_lib, code))) v.symbol],
        ['C', 'C.named', 'C.m', 'extension.e'],
      );
    });

    test('a local function is measured with its enclosing function', () {
      final code = 'void f() {\n  ${_function('g', 51)}\n}';
      expect(_show(checkFunctionLines(parseSource(_lib, code))), ['f:1:53:50']);
    });

    test('in tests, main and group are exempt, each test body measured', () {
      final code =
          'void main() {\n'
          "  group('g', () {\n"
          "    test('short', () {\n${_lines(10)}\n    });\n"
          "    testWidgets('long', (t) async {\n${_lines(50)}\n    });\n"
          '  });\n'
          "  test('x \$y', () {\n${_lines(50)}\n  });\n"
          "  test('no body', f);\n"
          '}\n'
          '${_function('helper', 51)}\n';
      expect(_show(checkFunctionLines(parseSource(_test, code))), [
        'long:15:52:50',
        "'x \$y':68:52:50",
        'helper:122:51:50',
      ]);
    });

    test('in lib files, main is measured and test is a call', () {
      final code =
          'void main() {\n'
          "  test('t', () {\n${_lines(50)}\n  });\n"
          '}\n';
      expect(_show(checkFunctionLines(parseSource(_lib, code))), [
        'main:1:54:50',
      ]);
    });

    test('a test without description is measured as empty', () {
      final code = 'void main() {\n  test(() {\n${_lines(50)}\n  });\n}\n';
      expect(_show(checkFunctionLines(parseSource(_test, code))), [':2:52:50']);
    });
  });
}
