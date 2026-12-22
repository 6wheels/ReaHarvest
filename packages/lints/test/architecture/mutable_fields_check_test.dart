import 'package:analyzer/dart/ast/ast.dart';
import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/mutable_fields_check.dart';
import 'package:test/test.dart';

/// The mutable fields counted in a class with [members].
int _count(String members) {
  final file = parseSource('packages/a/lib/a.dart', 'class C {\n$members\n}');
  return mutableFieldCount(file.unit.declarations.single as ClassDeclaration);
}

void main() {
  test('non-final fields are mutable', () {
    expect(_count('int a = 0; var b, c; late int d; int? e;'), 5);
  });

  test('final fields with a growable collection are mutable', () {
    expect(
      _count('''
        final a = <int>[];
        final b = {};
        final c = <int>{};
        final d = List.of(x);
        final e = List<int>.filled(1, 0);
        final f = Map.from(x);
        final g = Set.of(x);
        final h = List.generate(1, f);
        final i = new List.from(x);
      '''),
      9,
    );
  });

  test('an initializer list counts like a declaration', () {
    expect(_count('final List<int> a; final b; C() : a = [], b = 1;'), 1);
  });

  test('const collections, other calls, late final and static do not', () {
    expect(
      _count('''
        final a = const [1];
        final b = List.unmodifiable(x);
        final c = Map.unmodifiable(x);
        final d = x.toList();
        final int e;
        final f = Foo.of(x);
        late final g = <int>[];
        static var h = 0;
        static final i = <int>[];
        final k = new Other.from(x);
        final l = 1;
      '''),
      0,
    );
  });

  test('a class over 4 mutable fields fails with its count', () {
    const path = 'packages/a/lib/a.dart';
    final four = parseSource(path, 'class C { int a, b, c, d; }');
    expect(checkMutableFields(four), isEmpty);
    final five = parseSource(
      path,
      'class C { int a, b, c, d; }\nclass D { int a, b, c, d; var e; }',
    );
    expect(
      [
        for (final v in checkMutableFields(five))
          '${v.symbol}:${v.line}:${v.value}',
      ],
      ['D:2:5'],
    );
  });
}
