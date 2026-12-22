import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'source_file.dart';
import 'units.dart';
import 'violation.dart';

/// Deepest block nesting inside a unit.
const nestingLimit = 4;

/// `nesting`: the units of [file] nested deeper than [nestingLimit]. One
/// level per `if` (an `else if` chain stays at the level of its first `if`),
/// `for`, `while`, `do`, `switch`, `try` (its `catch` clauses at the same
/// level) and closure; collection `if`/`for`, `?:` and `??` add none.
List<Violation> checkNesting(SourceFile file) {
  final violations = <Violation>[];
  for (final unit in measuredUnits(file)) {
    final visitor = _DepthVisitor();
    unit.body.accept(visitor);
    if (visitor.deepest > nestingLimit) {
      violations.add(
        file.at(
          unit.node,
          'nesting',
          unit.symbol,
          value: visitor.deepest,
          limit: nestingLimit,
          offset: visitor.deepestOffset,
        ),
      );
    }
  }
  return violations;
}

class _DepthVisitor extends RecursiveAstVisitor<void> {
  var _depth = 0;
  var deepest = 0;
  var deepestOffset = 0;

  void _nested(AstNode node, void Function() visitChildren) {
    _depth++;
    if (_depth > deepest) {
      deepest = _depth;
      deepestOffset = node.offset;
    }
    visitChildren();
    _depth--;
  }

  @override
  void visitIfStatement(IfStatement node) {
    final parent = node.parent;
    if (parent is IfStatement && identical(parent.elseStatement, node)) {
      super.visitIfStatement(node);
    } else {
      _nested(node, () => super.visitIfStatement(node));
    }
  }

  @override
  void visitForStatement(ForStatement node) =>
      _nested(node, () => super.visitForStatement(node));

  @override
  void visitWhileStatement(WhileStatement node) =>
      _nested(node, () => super.visitWhileStatement(node));

  @override
  void visitDoStatement(DoStatement node) =>
      _nested(node, () => super.visitDoStatement(node));

  @override
  void visitSwitchStatement(SwitchStatement node) =>
      _nested(node, () => super.visitSwitchStatement(node));

  @override
  void visitSwitchExpression(SwitchExpression node) =>
      _nested(node, () => super.visitSwitchExpression(node));

  @override
  void visitTryStatement(TryStatement node) =>
      _nested(node, () => super.visitTryStatement(node));

  @override
  void visitFunctionExpression(FunctionExpression node) =>
      _nested(node, () => super.visitFunctionExpression(node));
}
