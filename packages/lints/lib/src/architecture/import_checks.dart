import 'package:analyzer/dart/ast/ast.dart';

import 'import_target.dart';
import 'source_file.dart';
import 'violation.dart';

/// Workspace packages each package may import (`layers.md`, "May import");
/// the app may import every package.
const _mayImport = {
  'domain': <String>{},
  'rpp': <String>{},
  'library': {'domain'},
  'reaper': {'rpp'},
  'repository': {'domain', 'rpp'},
  'index': {'domain', 'repository'},
  'lints': <String>{},
};

/// Folders of the app that every file of `ui/` may import.
const _uiImports = ['state/', 'ui/kit/', 'ui/common/', 'ui/shell/', 'theme/'];

/// The routes of the screens, under `apps/desktop/lib/`.
const uiRoutes = 'ui/routes.dart';

/// Packages outside the workspace that `ui/` may not import.
const _uiPlatformPackages = {'path', 'window_manager'};

typedef _Rule = bool Function(SourceFile file, ImportTarget target);

/// The import rules, by check: each says whether an import breaks it.
const Map<String, _Rule> _rules = {
  'layer-import': _breaksLayers,
  'ui-import': _breaksUi,
  'ui-feature-import': _breaksFeature,
  'ui-kit-import': _breaksKit,
  'ui-theme-layout': _breaksTokens,
  'ui-platform': _breaksUiPlatform,
};

/// The import checks on the imports and exports of [file] (a `lib/` file):
/// one breach per URI and check. Also `ui-theme-layout` for a file of
/// `theme/` outside `theme/tokens/` and `theme/material/`.
List<Violation> checkImports(SourceFile file) {
  if (file.isTest) return const [];
  final violations = <Violation>[];
  final theme = file.appLib;
  if (theme != null &&
      theme.startsWith('theme/') &&
      !theme.startsWith('theme/tokens/') &&
      !theme.startsWith('theme/material/')) {
    violations.add(file.at(file.unit, 'ui-theme-layout', ''));
  }
  for (final directive
      in file.unit.directives.whereType<NamespaceDirective>()) {
    final uri = directive.uri.stringValue;
    if (uri == null) continue;
    final target = ImportTarget.of(file, uri);
    for (final MapEntry(key: check, value: breaks) in _rules.entries) {
      if (breaks(file, target)) violations.add(file.at(directive, check, uri));
    }
  }
  return violations;
}

bool _breaksLayers(SourceFile file, ImportTarget target) {
  final own = file.package;
  final workspace = target.workspace;
  final pure = own == 'domain' || own == 'rpp' || file.inUi;
  if (pure && (target.dart == 'io' || target.dart == 'isolate')) return true;
  if (file.inUi && workspace == 'index') return true;
  if (own == 'app') return false;
  if (target.isFlutter) return true;
  return workspace != null &&
      workspace != own &&
      !(_mayImport[own]?.contains(workspace) ?? false);
}

/// Imports of `ui/` outside the kit; another feature folder is left to
/// `ui-feature-import`, `reaharvest_index` to `layer-import`.
bool _breaksUi(SourceFile file, ImportTarget target) {
  final source = file.appLib;
  if (!file.inUi || source!.startsWith('ui/kit/')) return false;
  final workspace = target.workspace;
  if (workspace == null || workspace == 'domain' || workspace == 'index') {
    return false;
  }
  final path = target.appLib;
  if (path == null) return true;
  if (_uiImports.any(path.startsWith) || path.startsWith('l10n/')) {
    return false;
  }
  // `ui/routes.dart` opens the screens: it imports every folder of `ui/`,
  // and every file of `ui/` imports it.
  if (path == uiRoutes || (source == uiRoutes && path.startsWith('ui/'))) {
    return false;
  }
  final folder = uiFolderOf(path);
  if (folder != null && folder == uiFolderOf(source)) return false;
  return !(featureOf(source) != null && featureOf(path) != null);
}

bool _breaksFeature(SourceFile file, ImportTarget target) {
  final from = file.inUi ? featureOf(file.appLib!) : null;
  final path = target.appLib;
  if (from == null || path == null) return false;
  final to = featureOf(path);
  return to != null && to != from;
}

bool _breaksKit(SourceFile file, ImportTarget target) {
  if (!(file.appLib?.startsWith('ui/kit/') ?? false)) return false;
  if (target.dart != null || target.isFlutter) return false;
  final path = target.appLib;
  return path == null ||
      !(path.startsWith('theme/') || path.startsWith('ui/kit/'));
}

bool _breaksTokens(SourceFile file, ImportTarget target) =>
    (file.appLib?.startsWith('theme/tokens/') ?? false) &&
    (target.appLib?.startsWith('theme/material/') ?? false);

bool _breaksUiPlatform(SourceFile file, ImportTarget target) =>
    file.inUi && _uiPlatformPackages.contains(target.external);
