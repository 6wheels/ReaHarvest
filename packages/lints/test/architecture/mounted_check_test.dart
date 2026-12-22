import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/mounted_check.dart';
import 'package:test/test.dart';

/// The lines of the `ui-mounted` breaches of a `State` method holding
/// [body] (from line 3).
List<int> _lines(String body, {String superclass = 'State<W>'}) {
  final code =
      'class S extends $superclass {\n'
      '  Future<void> m() async {\n$body\n  }\n'
      '}';
  final file = parseSource('apps/desktop/lib/ui/a/a.dart', code);
  return [for (final v in checkMounted(file)) v.line];
}

void main() {
  test('a use of context, setState or widget after an await fails', () {
    expect(_lines('await a();\nsetState(() {});'), [4]);
    expect(_lines('await a();\nb(context);'), [4]);
    expect(_lines('await a();\nwidget.onDone();'), [4]);
    expect(_lines('await a();\nb();\nsetState(() {});\nwidget.c();'), [5, 6]);
  });

  test('a use before the await passes', () {
    expect(_lines('setState(() {});\nawait a(context);'), isEmpty);
  });

  test('a mounted guard clears the await', () {
    for (final guard in [
      'if (!mounted) return;',
      'if (!context.mounted) return;',
      'if (!mounted) { return; }',
      'if (a || !mounted) return;',
      'if ((!mounted)) return;',
    ]) {
      expect(
        _lines('await a();\n$guard\nsetState(() {});'),
        isEmpty,
        reason: guard,
      );
    }
    expect(
      _lines('await a();\nif (!mounted) return;\nawait b();\nsetState(() {});'),
      [6],
    );
  });

  test('a condition that is not a guard does not clear it', () {
    for (final notGuard in [
      'if (mounted) return;',
      'if (!mounted) b();',
      'if (!mounted) return; else b();',
      'if (!mounted) { b(); return; }',
      'if (a && !mounted) return;',
      'if (!a) return;',
    ]) {
      expect(_lines('await a();\n$notGuard\nsetState(() {});'), [
        5,
      ], reason: notGuard);
    }
  });

  test('a use under if (mounted) is guarded', () {
    expect(_lines('await a();\nif (mounted) setState(() {});'), isEmpty);
    expect(
      _lines('await a();\nif (b && context.mounted) { setState(() {}); }'),
      isEmpty,
    );
    expect(_lines('await a();\nif ((mounted)) { setState(() {}); }'), isEmpty);
  });

  test('nested blocks keep the state of their position', () {
    expect(_lines('await a();\nif (b) {\n  setState(() {});\n}'), [5]);
    expect(_lines('if (b) {\n  setState(() {});\n}\nawait a();'), isEmpty);
    expect(
      _lines(
        'try {\n  await a();\n} finally {\n  if (mounted) setState(() {});\n}',
      ),
      isEmpty,
    );
    expect(
      _lines('try {\n  await a();\n} catch (e) {\n  setState(() {});\n}'),
      [6],
    );
    expect(_lines('if (b) {\n  await a();\n  setState(() {});\n}'), [5]);
    expect(_lines('if (b) {\n  await a();\n}\nsetState(() {});'), [6]);
  });

  test('await for counts as an await', () {
    expect(_lines('await for (final e in s) {}\nsetState(() {});'), [4]);
  });

  test('a closure is read on its own', () {
    expect(_lines('await a();\nfinal f = () => setState(() {});'), isEmpty);
    expect(_lines('b(() async {\n  await a();\n  setState(() {});\n});'), [5]);
    expect(
      _lines('b(() async {\n  await a();\n});\nsetState(() {});'),
      isEmpty,
    );
  });

  test('only the classes of a State in the app are checked', () {
    expect(
      _lines('await a();\nsetState(() {});', superclass: 'ConsumerState<W>'),
      [4],
    );
    expect(
      _lines('await a();\nsetState(() {});', superclass: 'Other'),
      isEmpty,
    );
    final package = parseSource(
      'packages/a/lib/a.dart',
      'class S extends State<W> { f() async { await a(); setState(); } }',
    );
    expect(checkMounted(package), isEmpty);
    final noSuper = parseSource(
      'apps/desktop/lib/a.dart',
      'class S { f() async { await a(); setState(); } }',
    );
    expect(checkMounted(noSuper), isEmpty);
  });
}
