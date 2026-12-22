import 'package:analyzer/dart/analysis/utilities.dart';

import 'import_checks.dart';
import 'mounted_check.dart';
import 'mutable_fields_check.dart';
import 'nesting_check.dart';
import 'size_checks.dart';
import 'source_file.dart';
import 'ui_state_checks.dart';
import 'usage_checks.dart';
import 'violation.dart';
import 'widget_checks.dart';

/// The checks taking one file alone.
const List<List<Violation> Function(SourceFile)> _fileChecks = [
  checkFileLines,
  checkFunctionLines,
  checkNesting,
  checkMutableFields,
  checkImports,
  checkUsages,
  checkGlobalState,
  checkWidgets,
  checkMounted,
];

/// Parses [content], the file at [path] (relative to the repository root,
/// `/`-separated). Syntax only: the errors of the file are not checked.
SourceFile parseSource(String path, String content) => SourceFile(
  path,
  parseString(content: content, throwIfDiagnostics: false).unit,
);

/// The violations of every check on [files], in order of file and line.
List<Violation> checkFiles(List<SourceFile> files) {
  final services = serviceProviderNames(files);
  final violations = [
    for (final file in files) ...[
      for (final check in _fileChecks) ...check(file),
      ...checkDialogServices(file, services),
    ],
  ];
  return violations..sort(
    (a, b) =>
        a.path != b.path ? a.path.compareTo(b.path) : a.line.compareTo(b.line),
  );
}
