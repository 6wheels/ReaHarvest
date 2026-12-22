import 'package:analyzer/dart/ast/ast.dart';

import 'violation.dart';

/// Folders checked, relative to the repository root; `*` is any package.
final _checked = RegExp(
  r'^(packages/[^/]+/(lib|test)|apps/desktop/(lib|test|integration_test))/',
);

/// Whether the Dart file at [path] (relative to the repository root,
/// `/`-separated) is checked: in a checked folder and not generated.
bool isCheckedPath(String path) {
  if (!path.endsWith('.dart') || !_checked.hasMatch(path)) return false;
  final name = path.substring(path.lastIndexOf('/') + 1);
  final generated =
      name.endsWith('.g.dart') ||
      (path.contains('/lib/l10n/') && name.startsWith('app_localizations'));
  return !generated;
}

/// A parsed file and where it sits in the workspace.
class SourceFile {
  SourceFile(this.path, this.unit);

  /// Relative to the repository root, `/`-separated.
  final String path;
  final CompilationUnit unit;

  /// Under a `test/` or `integration_test/` folder.
  bool get isTest => path.split('/')[2] != 'lib';

  /// The workspace package holding the file: its folder name under
  /// `packages/`, or `app`.
  String get package =>
      path.startsWith('apps/desktop/') ? 'app' : path.split('/')[1];

  /// The path under `apps/desktop/lib/`, null for any other file.
  String? get appLib {
    const lib = 'apps/desktop/lib/';
    return path.startsWith(lib) ? path.substring(lib.length) : null;
  }

  /// A file of `apps/desktop/lib/ui/`.
  bool get inUi => appLib?.startsWith('ui/') ?? false;

  /// 1-based line of [offset].
  int lineOf(int offset) => unit.lineInfo.getLocation(offset).lineNumber;

  /// Number of lines from the line of [first] to the line of [last].
  int linesBetween(int first, int last) => lineOf(last) - lineOf(first) + 1;

  /// A breach at [node], or at [offset] when given.
  Violation at(
    AstNode node,
    String check,
    String symbol, {
    int value = 1,
    int limit = 0,
    int? offset,
  }) => Violation(
    path: path,
    line: lineOf(offset ?? node.offset),
    check: check,
    symbol: symbol,
    value: value,
    limit: limit,
  );
}
