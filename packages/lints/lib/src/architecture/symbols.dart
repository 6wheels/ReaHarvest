import 'package:analyzer/dart/ast/ast.dart';

/// Name of a class, mixin, enum, extension or extension type; null for any
/// other node.
String? typeNameOf(AstNode node) => switch (node) {
  ClassDeclaration() => node.namePart.typeName.lexeme,
  MixinDeclaration() => node.name.lexeme,
  EnumDeclaration() => node.namePart.typeName.lexeme,
  ExtensionTypeDeclaration() => node.namePart.typeName.lexeme,
  ExtensionDeclaration() => node.name?.lexeme ?? 'extension',
  _ => null,
};

/// Name of the type declaring the member [node].
String _owner(AstNode node) {
  for (AstNode? at = node.parent; at != null; at = at.parent) {
    final name = typeNameOf(at);
    if (name != null) return name;
  }
  return '';
}

/// Symbol of a declaration: `Class.member`, `Class` for an unnamed
/// constructor, `function`, `variable`, `Class`; null for any other node.
String? declarationSymbol(AstNode node) {
  final type = typeNameOf(node);
  if (type != null) return type;
  return switch (node) {
    MethodDeclaration() => '${_owner(node)}.${node.name.lexeme}',
    ConstructorDeclaration(:final name?) => '${_owner(node)}.${name.lexeme}',
    ConstructorDeclaration() => _owner(node),
    FieldDeclaration() =>
      '${_owner(node)}.${node.fields.variables.first.name.lexeme}',
    FunctionDeclaration(:final parent) when parent is CompilationUnit =>
      node.name.lexeme,
    TopLevelVariableDeclaration() => node.variables.variables.first.name.lexeme,
    _ => null,
  };
}

/// Symbol of the declaration enclosing [node]; empty outside any (a
/// directive).
String enclosingSymbol(AstNode node) {
  for (AstNode? at = node; at != null; at = at.parent) {
    final symbol = declarationSymbol(at);
    if (symbol != null) return symbol;
  }
  return '';
}

/// The first enclosing method or top-level function of [node], skipping
/// closures and local functions.
AstNode? enclosingFunction(AstNode node) {
  for (AstNode? at = node.parent; at != null; at = at.parent) {
    if (at is MethodDeclaration) return at;
    if (at is FunctionDeclaration && at.parent is CompilationUnit) return at;
  }
  return null;
}

/// Whether [node] sits in a method named `build`, closures included.
bool inBuild(AstNode node) {
  final function = enclosingFunction(node);
  return function is MethodDeclaration && function.name.lexeme == 'build';
}

/// Name of a type or of a function called or referenced at [node], as
/// written: `Timer` for `Timer(…)`, `Timer.periodic(…)` and `new Timer()`.
/// Null for any other node.
String? createdTypeName(AstNode node) => switch (node) {
  InstanceCreationExpression() => constructionOf(node).$1,
  MethodInvocation(target: null) => node.methodName.name,
  MethodInvocation(target: SimpleIdentifier(:final name))
      when _isTypeName(name) =>
    name,
  _ => null,
};

/// Type and constructor of [node]: `(List, from)` for `new List.from(x)`,
/// which the parser reads as a type `from` of a prefix `List`.
(String, String?) constructionOf(InstanceCreationExpression node) {
  final name = node.constructorName;
  final type = name.type.name.lexeme;
  final prefix = name.type.importPrefix?.name.lexeme;
  if (name.name == null && prefix != null && _isTypeName(prefix)) {
    return (prefix, type);
  }
  return (type, name.name?.name);
}

/// Whether [name] reads as a type (capitalized, private prefix ignored).
bool _isTypeName(String name) {
  final bare = name.replaceFirst(RegExp(r'^_+'), '');
  return bare.isNotEmpty &&
      bare[0] == bare[0].toUpperCase() &&
      bare[0] != bare[0].toLowerCase();
}

/// Whether [node] constructs a type named by [matches] (before resolution,
/// a construction without `new` is a method invocation).
bool constructs(AstNode node, bool Function(String) matches) {
  final name = createdTypeName(node);
  return name != null && _isTypeName(name) && matches(name);
}

/// Whether [node] calls [method] on the variable [target]: `ref.read(…)`.
bool callsOn(AstNode node, String target, String method) =>
    node is MethodInvocation &&
    node.methodName.name == method &&
    node.target is SimpleIdentifier &&
    (node.target! as SimpleIdentifier).name == target;
