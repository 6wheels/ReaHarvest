import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/nesting_check.dart';
import 'package:test/test.dart';

/// The depth and line of the nesting breaches of [body], the body of a
/// function `f`, in a lib file (or a test file with [inTest]).
List<String> _nesting(String body, {bool inTest = false}) {
  final path = inTest ? 'packages/a/test/a_test.dart' : 'packages/a/lib/a.dart';
  final code = inTest ? body : 'void f() {\n$body\n}';
  return [
    for (final v in checkNesting(parseSource(path, code)))
      '${v.symbol}:${v.line}:${v.value}',
  ];
}

/// Four levels of `if` around [inner].
String _four(String inner) =>
    'if (a) { if (b) { if (c) { if (d) {\n$inner\n} } } }';

void main() {
  test('four levels pass, a fifth fails at its line', () {
    expect(_nesting(_four('x();')), isEmpty);
    expect(_nesting(_four('if (e) x();')), ['f:3:5']);
  });

  test('each loop, switch, try and closure adds a level', () {
    for (final fifth in [
      'for (;;) {}',
      'for (final a in b) {}',
      'while (a) {}',
      'do {} while (a);',
      'switch (a) { default: }',
      'final b = switch (a) { _ => 1 };',
      'try {} finally {}',
      'final g = () {};',
      'void g() {}',
    ]) {
      expect(_nesting(_four(fifth)), ['f:3:5'], reason: fifth);
    }
  });

  test('an else-if chain stays at the level of its first if', () {
    final chain = 'if (e) {} else if (f) {} else if (g) {} else { x(); }';
    expect(_nesting('if (a) { if (b) { if (c) { $chain } } }'), isEmpty);
    expect(_nesting(_four(chain)), ['f:3:5']);
  });

  test('an if in an else block adds a level', () {
    expect(_nesting(_four('if (e) {} else { x(); }')), ['f:3:5']);
    expect(
      _nesting('if (a) { if (b) { if (c) { if (d) {} else { if (e) {} } } } }'),
      ['f:2:5'],
    );
  });

  test('catch clauses sit at the level of their try', () {
    final code =
        'if (a) { if (b) { if (c) { try {} on E { x(); } '
        'catch (e) { y(); } finally { z(); } } } }';
    expect(_nesting(code), isEmpty);
  });

  test('collection if and for, ?: and ?? add no level', () {
    final inner =
        'final l = [if (a) for (final b in c) if (d) b ?? (e ? f : g)];';
    expect(_nesting(_four(inner)), isEmpty);
  });

  test('the deepest point is reported once per function', () {
    expect(_nesting(_four('if (e) { if (f) {} }')), ['f:3:6']);
  });

  test('a test body starts at level 0, inside main and group', () {
    final code =
        "void main() { group('g', () { test('t', () {\n"
        '${_four('x();')}\n'
        '}); }); }';
    expect(_nesting(code, inTest: true), isEmpty);
    final deeper =
        "void main() { group('g', () { test('t', () {\n"
        '${_four('if (e) x();')}\n'
        '}); }); }';
    expect(_nesting(deeper, inTest: true), ['t:3:5']);
  });

  test('methods and constructors are measured', () {
    final code =
        'class C {\n'
        '  C() { ${_four('if (e) x();')} }\n'
        '  void m() { ${_four('if (e) x();')} }\n'
        '}';
    expect(
      [
        for (final v in checkNesting(
          parseSource('packages/a/lib/a.dart', code),
        ))
          v.symbol,
      ],
      ['C', 'C.m'],
    );
  });
}
