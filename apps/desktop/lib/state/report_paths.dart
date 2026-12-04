import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

/// Absolute path of [path], relative to the library at [root].
String _absolute(String root, String path) =>
    p.joinAll([root, ...path.split('/')]);

/// Kinds whose detail is a path of the library, one per line.
const _pathDetails = {
  ReportKind.targetExists,
  ReportKind.folderMoved,
  ReportKind.projectMoved,
  ReportKind.backupMoved,
  ReportKind.mediaMoved,
  ReportKind.mediaCopied,
  ReportKind.referencedByPlugin,
  ReportKind.fileMovedToAssets,
  ReportKind.referencedByProject,
  ReportKind.projectUnreadable,
};

/// [report] of the library at [root], with absolute paths, details
/// included.
Report rootedReport(String root, Report report) => Report({
  for (final MapEntry(key: kind, value: items) in report.items.entries)
    kind: [
      for (final item in items)
        switch (item.detail) {
          final detail? when _pathDetails.contains(kind) => ReportItem(
            _absolute(root, item.path),
            [for (final line in detail.split('\n')) _absolute(root, line)]
                .join('\n'),
          ),
          _ => item.withPath(_absolute(root, item.path)),
        },
    ],
});

/// Absolute path of the project file of [version] of [title], in the
/// library [entry] (in the root of the title).
String versionPath(LibraryEntry entry, Title title, Version version) =>
    p.joinAll([
      entry.rootOf(title.source),
      ...title.path.split('/'),
      ...version.fileName.split('/'),
    ]);
