import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'source_file.dart';
import 'symbols.dart';

/// A piece of code measured by `function-lines` and `nesting`: a function,
/// a method, a constructor, or the body of a `test` or `testWidgets`.
class MeasuredUnit {
  const MeasuredUnit(this.symbol, this.node, this.firstOffset, this.body);

  final String symbol;
  final AstNode node;

  /// Start of its signature: doc comment and annotations excluded.
  final int firstOffset;

  /// What its nesting is measured on.
  final AstNode body;
}

/// The measured units of [file]. In test files, `main` and the closures of
/// `group` are not units; each body of a `test` or `testWidgets` is.
List<MeasuredUnit> measuredUnits(SourceFile file) {
  final visitor = _UnitVisitor(file.isTest);
  file.unit.accept(visitor);
  return visitor.units;
}

/// The test functions whose body is a unit.
const _testFunctions = {'test', 'testWidgets'};

class _UnitVisitor extends RecursiveAstVisitor<void> {
  _UnitVisitor(this.isTest);

  final bool isTest;
  final units = <MeasuredUnit>[];

  void _declaration(Declaration node, AstNode body) {
    final symbol = declarationSymbol(node);
    if (symbol == null) return;
    units.add(
      MeasuredUnit(
        symbol,
        node,
        node.firstTokenAfterCommentAndMetadata.offset,
        body,
      ),
    );
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _declaration(node, node.body);
    super.visitMethodDeclaration(node);
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    _declaration(node, node.body);
    super.visitConstructorDeclaration(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    final exempt = isTest && node.name.lexeme == 'main';
    if (!exempt) _declaration(node, node.functionExpression.body);
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final body = isTest ? _testBody(node) : null;
    if (body != null) {
      final symbol = testDescription(node);
      units.add(MeasuredUnit(symbol, body, body.offset, body.body));
    }
    super.visitMethodInvocation(node);
  }

  static FunctionExpression? _testBody(MethodInvocation node) {
    if (node.target != null) return null;
    if (!_testFunctions.contains(node.methodName.name)) return null;
    return node.argumentList.arguments
        .whereType<FunctionExpression>()
        .firstOrNull;
  }
}

/// The description of the `test` call [node], as written when it is not a
/// plain string.
String testDescription(MethodInvocation node) {
  final first = node.argumentList.arguments.firstOrNull;
  return switch (first) {
    SimpleStringLiteral(:final value) => value,
    null || FunctionExpression() => '',
    _ => first.toSource(),
  };
}
