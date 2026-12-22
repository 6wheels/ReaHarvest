/// One breach of a rule of the architecture check
/// (`docs/architecture/guardrails.md`).
class Violation {
  const Violation({
    required this.path,
    required this.line,
    required this.check,
    required this.symbol,
    required this.value,
    required this.limit,
  });

  /// File, relative to the repository root, `/`-separated.
  final String path;

  /// 1-based line of the breach.
  final int line;

  /// Name of the check (`file-lines`, `ui-then`…).
  final String check;

  /// What the quarantine entry is keyed on, besides the file and the check;
  /// empty for the file itself.
  final String symbol;

  /// Measured value (lines, depth, fields), or 1 for one occurrence.
  final int value;

  /// Highest value allowed (0 for a forbidden construct).
  final int limit;

  @override
  String toString() {
    final what = symbol.isEmpty ? '' : '  $symbol';
    return '$path:$line  $check$what  value $value (limit $limit)';
  }
}

/// Checks whose quarantined value is a measure (the highest one under a
/// key); the value of every other check is its number of occurrences.
const measuredChecks = {
  'file-lines',
  'function-lines',
  'nesting',
  'mutable-fields',
};
