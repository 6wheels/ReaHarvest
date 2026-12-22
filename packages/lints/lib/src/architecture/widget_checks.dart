import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'build_purity.dart';
import 'source_file.dart';
import 'symbols.dart';
import 'violation.dart';

/// Lines of a builder closure passed inline.
const builderLimit = 15;

/// `ui-widget-function`, `ui-pure-build` (in `apps/desktop/lib/`) and
/// `ui-ref-watch` (in `ui/`) on [file].
List<Violation> checkWidgets(SourceFile file) {
  if (file.appLib == null) return const [];
  final visitor = _WidgetVisitor(file);
  file.unit.accept(visitor);
  return visitor.violations;
}

class _WidgetVisitor extends RecursiveAstVisitor<void> {
  _WidgetVisitor(this.file);

  final SourceFile file;
  final violations = <Violation>[];

  void _add(AstNode node, String check, {int value = 1, int limit = 0}) =>
      violations.add(
        file.at(node, check, enclosingSymbol(node), value: value, limit: limit),
      );

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    if (node.name.lexeme == 'build') {
      if (_takesContext(node)) {
        for (final impure in impureNodes(node)) {
          _add(impure, 'ui-pure-build');
        }
      }
    } else if (_returnsWidget(node.returnType)) {
      _add(node, 'ui-widget-function');
    }
    super.visitMethodDeclaration(node);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (node.name.lexeme != 'build' && _returnsWidget(node.returnType)) {
      _add(node, 'ui-widget-function');
    }
    super.visitFunctionDeclaration(node);
  }

  @override
  void visitFunctionExpression(FunctionExpression node) {
    final parent = node.parent;
    if (parent is NamedArgument &&
        parent.name.lexeme.toLowerCase().endsWith('builder')) {
      final lines = file.linesBetween(node.offset, node.end);
      if (lines > builderLimit) {
        _add(node, 'ui-widget-function', value: lines, limit: builderLimit);
      }
    }
    super.visitFunctionExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (file.inUi && callsOn(node, 'ref', 'watch') && !inBuild(node)) {
      _add(node, 'ui-ref-watch');
    }
    super.visitMethodInvocation(node);
  }
}

/// A widget `build`: its first parameter is a `BuildContext` (the `build`
/// of a notifier takes none).
bool _takesContext(MethodDeclaration node) {
  final first = node.parameters?.parameters.firstOrNull;
  final type = first is RegularFormalParameter ? first.type : null;
  return type is NamedType && type.name.lexeme == 'BuildContext';
}

bool _returnsWidget(TypeAnnotation? type) =>
    type is NamedType && type.name.lexeme == 'Widget';
