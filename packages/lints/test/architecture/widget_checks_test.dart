import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/widget_checks.dart';
import 'package:test/test.dart';

const _ui = 'apps/desktop/lib/ui/library/a.dart';

/// The breaches of [code], as `check symbol` (with `value` when measured).
List<String> _found(String code, {String path = _ui}) => [
  for (final v in checkWidgets(parseSource(path, code)))
    '${v.check} ${v.symbol}${v.limit == 0 ? '' : ' ${v.value}'}',
];

/// A widget whose `build` holds [body].
String _build(String body) =>
    'class W extends State<X> {\n'
    '  Widget build(BuildContext context) {\n$body\n    return x;\n  }\n'
    '}';

void main() {
  group('ui-widget-function', () {
    test('no method nor function returns a Widget, except build', () {
      expect(
        _found('''
          Widget a() => x;
          class C {
            Widget b() => x;
            Widget get c => x;
            Widget build(BuildContext context) {
              Widget d() => x;
              return d();
            }
            Widget? e() => x;
            List<Widget> f() => [];
          }
          Widget build() => x;
        '''),
        [
          'ui-widget-function a',
          'ui-widget-function C.b',
          'ui-widget-function C.c',
          'ui-widget-function C.build',
          'ui-widget-function C.e',
        ],
      );
    });

    test('a builder closure passed inline stays within 15 lines', () {
      String closure(String name, int lines) =>
          'final a = X($name: (context) {\n'
          '${List.filled(lines - 2, '  y();').join('\n')}\n'
          '});';
      expect(_found(closure('builder', 15)), isEmpty);
      expect(_found(closure('builder', 16)), ['ui-widget-function a 16']);
      expect(_found(closure('itemBuilder', 16)), ['ui-widget-function a 16']);
      expect(_found(closure('onPressed', 16)), isEmpty);
    });

    test('files outside the app lib are not checked', () {
      expect(
        _found('Widget a() => x;', path: 'packages/a/lib/a.dart'),
        isEmpty,
      );
    });
  });

  group('ui-pure-build', () {
    test('build assigns no field and changes no field collection', () {
      expect(
        _found(
          _build('''
            final local = <int>[];
            var count = 0;
            _a = 1;
            this.b = 2;
            _c++;
            --_d;
            count++;
            local.add(1);
            _e.add(1);
            _f.remove(1);
            this.g.clear();
            for (final h in local) { h.add(1); }
            if (x case final i) { i.clear(); }
            widget.items.add(1);
            context = y;
          '''),
        ),
        List.filled(7, 'ui-pure-build W.build'),
      );
    });

    test('build reads no provider and schedules nothing', () {
      expect(
        _found(
          _build('''
            final a = ref.read(aProvider);
            Future.delayed(d);
            Future(() {});
            scheduleMicrotask(f);
            WidgetsBinding.instance.addPostFrameCallback(f);
            ref.watch(bProvider);
          '''),
        ),
        List.filled(5, 'ui-pure-build W.build'),
      );
    });

    test('build constructs no controller, node, timer, painter, format', () {
      expect(
        _found(
          _build('''
            final a = TextEditingController();
            final b = ScrollController(initialScrollOffset: 1);
            final c = FocusNode();
            final d = Timer(t, f);
            final e = Timer.periodic(t, f);
            final f = TextPainter();
            final g = DateFormat.yMd();
            final h = RegExp('x');
            final i = new AnimationController(vsync: this);
            final j = PrimaryScrollController.of(context);
            final k = DefaultTabController.maybeOf(context);
            final l = Text('x');
          '''),
        ),
        List.filled(9, 'ui-pure-build W.build'),
      );
    });

    test('handlers and local functions are not part of the build', () {
      expect(
        _found(
          _build('''
            void save() { _a = 1; ref.read(p); }
            final w = Button(
              onPressed: () => ref.read(p).go(),
              onChanged: x ? null : (v) => setState(() => _items.add(v)),
              onTap: cb ?? () => ref.read(p).go(),
              builder: (context) => Text(ref.read(p)),
            );
          '''),
        ),
        ['ui-pure-build W.build'],
      );
    });

    test('the build of a notifier is not a widget build', () {
      expect(
        _found(
          'class N extends Notifier<int> {\n'
          '  int build() { _a = 1; return ref.read(p); }\n'
          '}',
        ),
        isEmpty,
      );
      expect(
        _found('class N { int build(int a) { _a = 1; return 0; } }'),
        isEmpty,
      );
    });
  });

  group('ui-ref-watch', () {
    test('ref.watch is called inside build only', () {
      expect(
        _found('''
          class W {
            Widget build(BuildContext context, WidgetRef ref) {
              final a = ref.watch(aProvider);
              return Builder(builder: (c) => Text(ref.watch(bProvider)));
            }
            void onTap() => ref.watch(cProvider);
            int get value => ref.watch(dProvider);
          }
          String label(WidgetRef ref) => ref.watch(eProvider);
          final f = () => ref.watch(fProvider);
        '''),
        [
          'ui-ref-watch W.onTap',
          'ui-ref-watch W.value',
          'ui-ref-watch label',
          'ui-ref-watch f',
        ],
      );
    });

    test('outside ui, ref.watch is not checked', () {
      expect(
        _found(
          'int a(Ref ref) => ref.watch(p);',
          path: 'apps/desktop/lib/state/a.dart',
        ),
        isEmpty,
      );
    });
  });
}
