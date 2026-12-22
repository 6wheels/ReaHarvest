import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'symbols.dart';

/// Types `build` may not construct, besides any `*Controller`.
const _builtElsewhere = {
  'FocusNode',
  'Timer',
  'TextPainter',
  'DateFormat',
  'RegExp',
  'Future',
};

/// Methods changing a collection.
const _changes = {'add', 'remove', 'clear'};

/// Static readers that look like constructions: `X.of(context)`.
const _readers = {'of', 'maybeOf'};

/// The nodes of the `build` method [node] that make it impure: a field
/// assigned, a field collection changed, `ref.read`, a `Future`, a timer, a
/// microtask or a post-frame callback scheduled, a controller, focus node,
/// timer, text painter, date format or regular expression constructed.
/// Event handlers (closures passed as `on…:`) and local functions are not
/// part of the build.
List<AstNode> impureNodes(MethodDeclaration node) {
  final locals = _LocalNames();
  node.accept(locals);
  final visitor = _ImpureVisitor(locals.names);
  node.body.accept(visitor);
  return visitor.found;
}

/// Names declared in a method: parameters, variables, loop and pattern
/// variables.
class _LocalNames extends RecursiveAstVisitor<void> {
  final names = <String>{};

  @override
  void visitRegularFormalParameter(RegularFormalParameter node) {
    if (node.name case final name?) names.add(name.lexeme);
    super.visitRegularFormalParameter(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    names.add(node.name.lexeme);
    super.visitVariableDeclaration(node);
  }

  @override
  void visitDeclaredIdentifier(DeclaredIdentifier node) {
    names.add(node.name.lexeme);
    super.visitDeclaredIdentifier(node);
  }

  @override
  void visitDeclaredVariablePattern(DeclaredVariablePattern node) {
    names.add(node.name.lexeme);
    super.visitDeclaredVariablePattern(node);
  }
}

class _ImpureVisitor extends GeneralizingAstVisitor<void> {
  _ImpureVisitor(this.locals);

  final Set<String> locals;
  final found = <AstNode>[];

  /// Whether [target] names a field: `this.x`, or a name not declared in
  /// the method.
  bool _isField(Expression? target) => switch (target) {
    SimpleIdentifier(:final name) => !locals.contains(name),
    PropertyAccess(:final target) => target is ThisExpression,
    _ => false,
  };

  bool _isImpure(AstNode node) => switch (node) {
    AssignmentExpression(:final leftHandSide) => _isField(leftHandSide),
    PrefixExpression(:final operand, :final operator)
        when operator.lexeme == '++' || operator.lexeme == '--' =>
      _isField(operand),
    PostfixExpression(:final operand, :final operator)
        when operator.lexeme == '++' || operator.lexeme == '--' =>
      _isField(operand),
    MethodInvocation(:final methodName, :final target)
        when _changes.contains(methodName.name) =>
      _isField(target),
    MethodInvocation(:final methodName, target: null)
        when methodName.name == 'scheduleMicrotask' =>
      true,
    MethodInvocation(:final methodName)
        when methodName.name == 'addPostFrameCallback' =>
      true,
    MethodInvocation(:final methodName)
        when _readers.contains(methodName.name) =>
      false,
    _ =>
      callsOn(node, 'ref', 'read') ||
          constructs(
            node,
            (type) =>
                type.endsWith('Controller') || _builtElsewhere.contains(type),
          ),
  };

  @override
  void visitNode(AstNode node) {
    if (_isImpure(node)) found.add(node);
    super.visitNode(node);
  }

  @override
  void visitFunctionDeclarationStatement(FunctionDeclarationStatement node) {}

  @override
  void visitFunctionExpression(FunctionExpression node) {
    if (!_isHandler(node)) super.visitFunctionExpression(node);
  }
}

/// A closure passed as an `on…:` argument, maybe through `?:` or `??`.
bool _isHandler(FunctionExpression node) {
  var parent = node.parent;
  while (parent is ConditionalExpression ||
      parent is ParenthesizedExpression ||
      (parent is BinaryExpression && parent.operator.lexeme == '??')) {
    parent = parent!.parent;
  }
  return parent is NamedArgument &&
      RegExp(r'^on[A-Z]').hasMatch(parent.name.lexeme);
}
