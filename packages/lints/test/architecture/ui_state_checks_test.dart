import 'package:reaharvest_lints/src/architecture/architecture_check.dart';
import 'package:reaharvest_lints/src/architecture/ui_state_checks.dart';
import 'package:test/test.dart';

const _ui = 'apps/desktop/lib/ui/library/a.dart';

/// The symbols of the `ui-global-state` breaches of [code].
List<String> _global(String code, {String path = _ui}) => [
  for (final v in checkGlobalState(parseSource(path, code))) v.symbol,
];

/// The symbols of the `ui-dialog-service` breaches of [code].
List<String> _dialog(String code, Set<String> services) => [
  for (final v in checkDialogServices(parseSource(_ui, code), services))
    '${v.check} ${v.symbol}',
];

void main() {
  group('ui-global-state', () {
    test('no provider declared in ui', () {
      expect(
        _global('''
          final a = Provider((ref) => 1);
          final b = StateProvider.autoDispose<int>((ref) => 0);
          final c = NotifierProvider<N, int>(N.new);
          final d = FutureProvider.autoDispose.family((ref, int id) => 1);
          final e = new ChangeNotifierProvider(x);
        '''),
        ['a', 'b', 'c', 'd', 'e'],
      );
    });

    test('no notifier declared in ui', () {
      expect(
        _global('''
          class A extends Notifier<int> {}
          class B extends AsyncNotifier<int> {}
          class C with ChangeNotifier {}
          class D extends StatelessWidget {}
          @riverpod
          int e(Ref ref) => 1;
          @Riverpod(keepAlive: true)
          class F extends _\$F {}
        '''),
        ['A', 'B', 'C', 'e', 'F'],
      );
    });

    test('no top-level var, no static mutable field', () {
      expect(
        _global('''
          var a = 1;
          int? b;
          final c = 1;
          const d = 2;
          class E {
            static var f = 1;
            static int? g;
            static final h = 1;
            static const i = 1;
            var j = 1;
          }
        '''),
        ['a', 'b', 'E.f', 'E.g'],
      );
    });

    test('a top-level GlobalKey only in the app navigator', () {
      const code = '''
        final a = GlobalKey<NavigatorState>();
        final GlobalKey b = x;
        final c = GlobalObjectKey(1);
      ''';
      expect(_global(code), ['a', 'b']);
      expect(_global(code, path: 'apps/desktop/lib/$appNavigator'), isEmpty);
    });

    test('outside ui, nothing is checked', () {
      expect(
        _global('var a = 1;', path: 'apps/desktop/lib/state/a.dart'),
        isEmpty,
      );
    });
  });

  group('ui-dialog-service', () {
    test('the providers of the services folder are listed', () {
      final files = [
        parseSource(
          'apps/desktop/lib/$servicesFolder/a.dart',
          'final aProvider = Provider(f), bProvider = Provider(g);\n'
              'void h() {}',
        ),
        parseSource('apps/desktop/lib/state/views/b.dart', 'final c = 1;'),
        parseSource('packages/a/lib/a.dart', 'final d = 1;'),
      ];
      expect(serviceProviderNames(files), {'aProvider', 'bProvider'});
    });

    test('a dialog and its state read no service provider', () {
      const code = '''
        class MoveDialog extends ConsumerWidget {
          void m(WidgetRef ref) => ref.read(aProvider).go();
        }
        class _MoveDialogState extends ConsumerState<MoveDialog> {
          void m() => ref.watch(bProvider.notifier);
        }
        class Page extends ConsumerWidget {
          void m(WidgetRef ref) => ref.read(aProvider).go();
        }
        class OtherDialog {
          void m(WidgetRef ref) => ref.read(viewProvider);
        }
      ''';
      expect(_dialog(code, {'aProvider', 'bProvider'}), [
        'ui-dialog-service MoveDialog.m',
        'ui-dialog-service _MoveDialogState.m',
      ]);
    });

    test('nothing is checked without services or outside the app', () {
      const code = 'class ADialog { void m() => aProvider; }';
      expect(_dialog(code, {}), isEmpty);
      final package = parseSource('packages/a/lib/a.dart', code);
      expect(checkDialogServices(package, {'aProvider'}), isEmpty);
    });
  });
}
