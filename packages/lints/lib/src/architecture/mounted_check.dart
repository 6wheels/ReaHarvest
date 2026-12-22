import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'source_file.dart';
import 'symbols.dart';
import 'violation.dart';

/// Names that need a mounted `State`.
const _needsMounted = {'context', 'setState', 'widget'};

/// `ui-mounted`: in a method of a `State` of `apps/desktop/lib/`, a
/// statement using `context`, `setState` or `widget` after an `await`, with
/// no `if (!mounted) return;` (or `!context.mounted`) between them.
/// Statements are read in order, nested blocks with the state of their
/// position; each closure is read on its own.
List<Violation> checkMounted(SourceFile file) {
  if (file.appLib == null) return const [];
  final visitor = _BodyVisitor();
  for (final node in file.unit.declarations.whereType<ClassDeclaration>()) {
    final superclass = node.extendsClause?.superclass.name.lexeme ?? '';
    if (superclass.endsWith('State')) node.accept(visitor);
  }
  return [
    for (final node in visitor.found)
      file.at(node, 'ui-mounted', enclosingSymbol(node)),
  ];
}

class _BodyVisitor extends RecursiveAstVisitor<void> {
  final found = <Statement>[];

  @override
  void visitBlockFunctionBody(BlockFunctionBody node) {
    _scan(node.block, false, found);
    super.visitBlockFunctionBody(node);
  }
}

/// Adds to [found] the statements of [block] using a `State` while
/// unmounted, [awaited] telling whether an `await` came before the block.
void _scan(Block block, bool awaited, List<Statement> found) {
  for (final statement in block.statements) {
    if (_isGuard(statement)) {
      awaited = false;
      continue;
    }
    final guarded =
        statement is IfStatement && _isMounted(statement.expression);
    final parts = _Parts();
    statement.accept(parts);
    if (awaited && !guarded && parts.uses) found.add(statement);
    for (final nested in parts.blocks) {
      final mounted = guarded && identical(nested, statement.thenStatement);
      final after =
          awaited || parts.awaits.any((offset) => offset < nested.offset);
      _scan(nested, after && !mounted, found);
    }
    if (parts.awaits.isNotEmpty) awaited = true;
  }
}

/// `!mounted` or `!context.mounted`, alone or in a `||` chain.
bool _isUnmounted(Expression condition) => switch (condition) {
  PrefixExpression(:final operator, :final operand)
      when operator.lexeme == '!' =>
    _isMounted(operand),
  BinaryExpression(:final operator, :final leftOperand, :final rightOperand)
      when operator.lexeme == '||' =>
    _isUnmounted(leftOperand) || _isUnmounted(rightOperand),
  ParenthesizedExpression(:final expression) => _isUnmounted(expression),
  _ => false,
};

/// `mounted` or `context.mounted`, alone or in a `&&` chain.
bool _isMounted(Expression condition) => switch (condition) {
  SimpleIdentifier(name: 'mounted') => true,
  PrefixedIdentifier(:final prefix, :final identifier) =>
    prefix.name == 'context' && identifier.name == 'mounted',
  BinaryExpression(:final operator, :final leftOperand, :final rightOperand)
      when operator.lexeme == '&&' =>
    _isMounted(leftOperand) || _isMounted(rightOperand),
  ParenthesizedExpression(:final expression) => _isMounted(expression),
  _ => false,
};

/// `if (!mounted) return;`, braces allowed.
bool _isGuard(Statement statement) {
  if (statement is! IfStatement || statement.elseStatement != null) {
    return false;
  }
  final then = statement.thenStatement;
  final returns =
      then is ReturnStatement ||
      (then is Block &&
          then.statements.length == 1 &&
          then.statements.single is ReturnStatement);
  return returns && _isUnmounted(statement.expression);
}

/// What a statement holds outside its closures: its uses of a `State` and
/// its outermost blocks (both outside nested blocks), its `await`s.
class _Parts extends RecursiveAstVisitor<void> {
  final blocks = <Block>[];
  final awaits = <int>[];
  var uses = false;
  var _depth = 0;

  @override
  void visitBlock(Block node) {
    if (_depth == 0) blocks.add(node);
    _depth++;
    super.visitBlock(node);
    _depth--;
  }

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (_depth == 0 && _needsMounted.contains(node.name)) uses = true;
  }

  @override
  void visitAwaitExpression(AwaitExpression node) {
    awaits.add(node.offset);
    super.visitAwaitExpression(node);
  }

  @override
  void visitForStatement(ForStatement node) {
    if (node.awaitKeyword != null) awaits.add(node.offset);
    super.visitForStatement(node);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {}
}
