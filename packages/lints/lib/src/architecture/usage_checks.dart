import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'source_file.dart';
import 'symbols.dart';
import 'violation.dart';

/// The file of `ui/kit/` that measures text.
const textMetricsHelper = 'ui/kit/text_metrics.dart';

/// The entry point of the app.
const appEntryPoint = 'apps/desktop/lib/main.dart';

/// A rule on single nodes: where it applies and what breaks it.
typedef _UsageRule = ({
  String check,
  bool Function(SourceFile file) scope,
  bool Function(AstNode node) breaks,
});

const List<_UsageRule> _rules = [
  (
    check: 'adapter-construction',
    scope: _outsideEntryAndTests,
    breaks: _buildsAdapter,
  ),
  (check: 'ui-platform', scope: _inUi, breaks: _usesPlatform),
  (check: 'ui-error-hooks', scope: _appOutsideEntry, breaks: _setsErrorHook),
  (check: 'ui-rule-in-widget', scope: _inUi, breaks: _readsRule),
  (check: 'ui-stateful-builder', scope: _inUi, breaks: _usesStatefulBuilder),
  (check: 'ui-text-metrics', scope: _outsideMetrics, breaks: _buildsPainter),
  (check: 'ui-then', scope: _inUi, breaks: _callsThen),
  (check: 'ui-blur', scope: _outsideKitAndTheme, breaks: _blurs),
  (check: 'ui-theme-read', scope: _outsideKitAndTheme, breaks: _readsTheme),
];

/// The rules on single nodes of [file], one breach per occurrence:
/// `adapter-construction`, `ui-platform` (names), `ui-error-hooks`,
/// `ui-rule-in-widget`, `ui-stateful-builder`, `ui-text-metrics`, `ui-then`,
/// `ui-blur`, `ui-theme-read`.
List<Violation> checkUsages(SourceFile file) {
  final rules = [
    for (final rule in _rules)
      if (rule.scope(file)) rule,
  ];
  if (rules.isEmpty) return const [];
  final visitor = _NodeVisitor(file, rules);
  file.unit.accept(visitor);
  return visitor.violations;
}

class _NodeVisitor extends GeneralizingAstVisitor<void> {
  _NodeVisitor(this.file, this.rules);

  final SourceFile file;
  final List<_UsageRule> rules;
  final violations = <Violation>[];

  @override
  void visitNode(AstNode node) {
    for (final rule in rules) {
      if (rule.breaks(node)) {
        violations.add(file.at(node, rule.check, enclosingSymbol(node)));
      }
    }
    super.visitNode(node);
  }
}

bool _inUi(SourceFile file) => file.inUi;

bool _outsideEntryAndTests(SourceFile file) =>
    !file.isTest && file.path != appEntryPoint;

bool _appOutsideEntry(SourceFile file) =>
    file.appLib != null && file.path != appEntryPoint;

bool _outsideMetrics(SourceFile file) =>
    file.appLib != null && file.appLib != textMetricsHelper;

bool _outsideKitAndTheme(SourceFile file) {
  final path = file.appLib;
  return path != null &&
      !path.startsWith('ui/kit/') &&
      !path.startsWith('theme/');
}

/// A reference to a type or a variable named [names]: `X`, `X(…)`, `X.y`.
bool _names(AstNode node, Set<String> names) => switch (node) {
  SimpleIdentifier(:final name) => names.contains(name),
  NamedType(:final name) => names.contains(name.lexeme),
  NamedArgument(:final name) => names.contains(name.lexeme),
  _ => false,
};

/// `T.member`, with or without an import prefix.
bool _member(AstNode node, String type, String member) => switch (node) {
  PrefixedIdentifier(:final prefix, :final identifier) =>
    prefix.name == type && identifier.name == member,
  PropertyAccess(
    target: PrefixedIdentifier(:final identifier),
    :final propertyName,
  ) =>
    identifier.name == type && propertyName.name == member,
  _ => false,
};

bool _buildsAdapter(AstNode node) {
  const name = 'MountedFolderStorage';
  // Before resolution, a tear-off `X.new` is a prefixed identifier.
  return constructs(node, (type) => type == name) || _member(node, name, 'new');
}

bool _usesPlatform(AstNode node) =>
    _names(node, const {'Process', 'Platform'}) ||
    (node is MethodInvocation &&
        node.target == null &&
        node.methodName.name == 'exit');

bool _setsErrorHook(AstNode node) {
  if (node is! AssignmentExpression) return false;
  final target = switch (node.leftHandSide) {
    PrefixedIdentifier(:final prefix, :final identifier)
        when identifier.name == 'onError' =>
      prefix,
    PropertyAccess(:final target?, :final propertyName)
        when propertyName.name == 'onError' =>
      target,
    _ => null,
  };
  final source = target?.toSource().toLowerCase() ?? '';
  return source.contains('fluttererror') ||
      source.contains('platformdispatcher');
}

bool _readsRule(AstNode node) =>
    _names(node, const {'isReadOnly', 'isFreeTree', 'createdBy'}) ||
    _member(node, 'LibraryMode', 'collab');

bool _usesStatefulBuilder(AstNode node) =>
    _names(node, const {'StatefulBuilder'});

bool _buildsPainter(AstNode node) =>
    constructs(node, (type) => type == 'TextPainter');

bool _callsThen(AstNode node) =>
    node is MethodInvocation &&
    node.target != null &&
    node.methodName.name == 'then';

bool _blurs(AstNode node) =>
    _names(node, const {'BackdropFilter'}) ||
    (node is MethodInvocation &&
        node.methodName.name == 'blur' &&
        (node.target?.toSource().endsWith('ImageFilter') ?? false));

bool _readsTheme(AstNode node) => switch (node) {
  PropertyAccess(:final target?, :final propertyName) =>
    const {'textTheme', 'colorScheme'}.contains(propertyName.name) &&
        callsOn(target, 'Theme', 'of'),
  _ => false,
};
