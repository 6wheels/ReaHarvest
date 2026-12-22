import 'source_file.dart';

/// What an import or export URI of a file points to.
class ImportTarget {
  const ImportTarget._({this.dart, this.workspace, this.external, this.appLib});

  /// Where [uri], written in [file], points to.
  factory ImportTarget.of(SourceFile file, String uri) {
    if (uri.startsWith('dart:')) return ImportTarget._(dart: uri.substring(5));
    if (uri.startsWith('package:')) {
      final slash = uri.indexOf('/');
      final name = uri.substring(8, slash < 0 ? uri.length : slash);
      if (name == 'reaharvest') {
        return ImportTarget._(
          workspace: 'app',
          appLib: uri.substring(slash + 1),
        );
      }
      if (name.startsWith('reaharvest_')) {
        return ImportTarget._(workspace: name.substring(11));
      }
      return ImportTarget._(external: name);
    }
    final path = _resolve(file.path, uri);
    const lib = 'apps/desktop/lib/';
    return ImportTarget._(
      workspace: file.package,
      appLib: path.startsWith(lib) ? path.substring(lib.length) : null,
    );
  }

  /// The library of a `dart:` URI (`io`, `async`…).
  final String? dart;

  /// The workspace package (`domain`, `app`…).
  final String? workspace;

  /// A package outside the workspace.
  final String? external;

  /// The file under `apps/desktop/lib/`, for an app file.
  final String? appLib;

  /// Flutter: its packages, or `dart:ui`.
  bool get isFlutter => _flutter.contains(external) || dart == 'ui';
}

/// The packages of Flutter, its design libraries included.
const _flutter = {'flutter', 'material_ui', 'cupertino_ui'};

/// [uri] relative to the file at [path], from the repository root.
String _resolve(String path, String uri) {
  final segments = path.split('/')..removeLast();
  for (final part in uri.split('/')) {
    if (part == '..') {
      segments.removeLast();
    } else if (part != '.') {
      segments.add(part);
    }
  }
  return segments.join('/');
}

/// Folders of `ui/` shared by every screen: not feature folders.
const sharedUiFolders = {'kit', 'common', 'shell'};

/// The folder under `ui/` holding [appLib] (`library` for
/// `ui/library/page.dart`); null outside a folder of `ui/`.
String? uiFolderOf(String appLib) {
  final parts = appLib.split('/');
  return parts.length > 2 && parts.first == 'ui' ? parts[1] : null;
}

/// The feature folder holding [appLib]; null outside one.
String? featureOf(String appLib) {
  final folder = uiFolderOf(appLib);
  return sharedUiFolders.contains(folder) ? null : folder;
}
