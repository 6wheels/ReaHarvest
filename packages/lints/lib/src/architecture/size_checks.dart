import 'source_file.dart';
import 'units.dart';
import 'violation.dart';

/// Lines of a `lib/` file.
const libFileLimit = 400;

/// Lines of a test file.
const testFileLimit = 800;

/// Lines of a function, a method, a constructor or a test body.
const functionLimit = 50;

/// `file-lines`: the physical lines of [file] over its budget.
List<Violation> checkFileLines(SourceFile file) {
  final unit = file.unit;
  final starts = unit.lineInfo.lineStarts;
  // A final line break opens no line.
  final lines = starts.last == unit.end ? starts.length - 1 : starts.length;
  final limit = file.isTest ? testFileLimit : libFileLimit;
  if (lines <= limit) return const [];
  return [file.at(unit, 'file-lines', '', value: lines, limit: limit)];
}

/// `function-lines`: the units of [file] longer than [functionLimit], from
/// their signature to their end.
List<Violation> checkFunctionLines(SourceFile file) => [
  for (final unit in measuredUnits(file))
    if (file.linesBetween(unit.firstOffset, unit.node.end) case final lines
        when lines > functionLimit)
      file.at(
        unit.node,
        'function-lines',
        unit.symbol,
        value: lines,
        limit: functionLimit,
        offset: unit.firstOffset,
      ),
];
