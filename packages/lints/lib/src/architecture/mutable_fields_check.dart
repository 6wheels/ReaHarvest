import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'source_file.dart';
import 'symbols.dart';
import 'violation.dart';

/// Mutable instance fields of a class.
const mutableFieldsLimit = 4;

/// Constructors building a growable collection, by type.
const _growable = {
  'List': {'of', 'from', 'filled', 'generate'},
  'Map': {'of', 'from'},
  'Set': {'of', 'from'},
};

/// `mutable-fields`: the classes of [file] with more than
/// [mutableFieldsLimit] mutable instance fields.
List<Violation> checkMutableFields(SourceFile file) {
  final visitor = _ClassVisitor();
  file.unit.accept(visitor);
  return [
    for (final node in visitor.classes)
      if (mutableFieldCount(node) case final count
          when count > mutableFieldsLimit)
        file.at(
          node,
          'mutable-fields',
          typeNameOf(node)!,
          value: count,
          limit: mutableFieldsLimit,
        ),
  ];
}

class _ClassVisitor extends RecursiveAstVisitor<void> {
  final classes = <ClassDeclaration>[];

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    classes.add(node);
    super.visitClassDeclaration(node);
  }
}

/// Mutable instance fields of [node]: non-`final` fields, and `final` ones
/// initialized with a growable collection. `late final` and `static` fields
/// do not count.
int mutableFieldCount(ClassDeclaration node) {
  final members = node.body.members;
  final initializers = <String, Expression>{
    for (final constructor in members.whereType<ConstructorDeclaration>())
      for (final init
          in constructor.initializers.whereType<ConstructorFieldInitializer>())
        init.fieldName.name: init.expression,
  };
  var count = 0;
  for (final field in members.whereType<FieldDeclaration>()) {
    if (field.isStatic) continue;
    final list = field.fields;
    if (list.isConst || (list.isLate && list.isFinal)) continue;
    for (final variable in list.variables) {
      final value = variable.initializer ?? initializers[variable.name.lexeme];
      if (!list.isFinal || (value != null && _isGrowable(value))) count++;
    }
  }
  return count;
}

bool _isGrowable(Expression value) => switch (value) {
  ListLiteral(:final constKeyword) => constKeyword == null,
  SetOrMapLiteral(:final constKeyword) => constKeyword == null,
  InstanceCreationExpression() => switch (constructionOf(value)) {
    (final type, final constructor) =>
      _growable[type]?.contains(constructor) ?? false,
  },
  MethodInvocation(target: SimpleIdentifier(:final name), :final methodName) =>
    _growable[name]?.contains(methodName.name) ?? false,
  _ => false,
};
