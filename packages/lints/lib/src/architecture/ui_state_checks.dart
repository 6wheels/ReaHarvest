import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'source_file.dart';
import 'symbols.dart';
import 'violation.dart';

/// The only file of `ui/` that may declare a top-level `GlobalKey`.
const appNavigator = 'ui/shell/app_navigator.dart';

/// The folder of the services, under `apps/desktop/lib/`.
const servicesFolder = 'state/services/';

/// Names of the top-level variables (the providers) declared in
/// [servicesFolder], among [files].
Set<String> serviceProviderNames(Iterable<SourceFile> files) => {
  for (final file in files)
    if (file.appLib?.startsWith(servicesFolder) ?? false)
      for (final declaration
          in file.unit.declarations.whereType<TopLevelVariableDeclaration>())
        for (final variable in declaration.variables.variables)
          variable.name.lexeme,
};

/// `ui-global-state`: in `ui/`, a provider or a notifier declared, a
/// top-level non-`final` variable, a `static` non-`final` field, a
/// top-level `GlobalKey` outside [appNavigator].
List<Violation> checkGlobalState(SourceFile file) {
  if (!file.inUi) return const [];
  final found = <AstNode>[];
  for (final declaration in file.unit.declarations) {
    if (_annotatedRiverpod(declaration)) found.add(declaration);
    switch (declaration) {
      case TopLevelVariableDeclaration(:final variables):
        if (_isGlobalState(variables, file.appLib == appNavigator)) {
          found.add(declaration);
        }
      case ClassDeclaration():
        if (_isNotifier(declaration)) found.add(declaration);
        found.addAll(
          declaration.body.members.whereType<FieldDeclaration>().where(
            (field) => field.isStatic && !_isFinal(field.fields),
          ),
        );
      default:
    }
  }
  return [
    for (final node in found)
      file.at(node, 'ui-global-state', declarationSymbol(node)!),
  ];
}

bool _isFinal(VariableDeclarationList list) => list.isFinal || list.isConst;

bool _isGlobalState(VariableDeclarationList list, bool mayHoldKey) {
  if (!_isFinal(list)) return true;
  final type = list.type;
  if (!mayHoldKey && type is NamedType && type.name.lexeme == 'GlobalKey') {
    return true;
  }
  for (final variable in list.variables) {
    final root = _rootName(variable.initializer);
    if (root == null) continue;
    if (root.endsWith('Provider')) return true;
    if (!mayHoldKey && root == 'GlobalKey') return true;
  }
  return false;
}

/// The name at the root of a call chain: `Provider` for
/// `Provider.autoDispose.family<…>(…)`.
String? _rootName(Expression? expression) => switch (expression) {
  SimpleIdentifier(:final name) => name,
  PrefixedIdentifier(:final prefix) => prefix.name,
  PropertyAccess(:final target) => _rootName(target),
  MethodInvocation(target: null, :final methodName) => methodName.name,
  MethodInvocation(:final target) => _rootName(target),
  InstanceCreationExpression(:final constructorName) =>
    constructorName.type.name.lexeme,
  _ => null,
};

bool _annotatedRiverpod(Declaration declaration) => declaration.metadata.any(
  (annotation) => const {'riverpod', 'Riverpod'}.contains(annotation.name.name),
);

bool _isNotifier(ClassDeclaration node) => [
  ?node.extendsClause?.superclass,
  ...?node.withClause?.mixinTypes,
].any((type) => type.name.lexeme.endsWith('Notifier'));

/// `ui-dialog-service`: in a class whose name ends in `Dialog` (or its
/// `State`), a read of a provider among [services].
List<Violation> checkDialogServices(SourceFile file, Set<String> services) {
  if (file.appLib == null || services.isEmpty) return const [];
  final visitor = _ServiceReadVisitor(services);
  for (final node in file.unit.declarations.whereType<ClassDeclaration>()) {
    final name = typeNameOf(node)!;
    if (name.endsWith('Dialog') || name.endsWith('DialogState')) {
      node.accept(visitor);
    }
  }
  return [
    for (final node in visitor.found)
      file.at(node, 'ui-dialog-service', enclosingSymbol(node)),
  ];
}

class _ServiceReadVisitor extends RecursiveAstVisitor<void> {
  _ServiceReadVisitor(this.services);

  final Set<String> services;
  final found = <SimpleIdentifier>[];

  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    if (services.contains(node.name)) found.add(node);
  }
}
