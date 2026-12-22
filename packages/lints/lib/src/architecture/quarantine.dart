import 'dart:convert';

import 'violation.dart';

/// Where an entry applies: file, check and symbol.
typedef QuarantineKey = (String file, String check, String symbol);

/// A quarantined violation (`tool/architecture_quarantine.json`): code to
/// dismantle, with its measured value and the issue that dismantles it.
class QuarantineEntry {
  const QuarantineEntry(this.key, this.value, this.issue);

  final QuarantineKey key;
  final int value;

  /// Null until set by hand: the check fails meanwhile.
  final int? issue;

  Map<String, Object?> toJson() => {
    'file': key.$1,
    'check': key.$2,
    if (key.$3.isNotEmpty) 'symbol': key.$3,
    'value': value,
    'issue': issue,
  };

  static QuarantineEntry fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      throw const FormatException('A quarantine entry is not an object.');
    }
    final file = json['file'];
    final check = json['check'];
    final symbol = json['symbol'] ?? '';
    final value = json['value'];
    final issue = json['issue'];
    if (file is! String ||
        check is! String ||
        symbol is! String ||
        value is! int ||
        (issue != null && issue is! int)) {
      throw FormatException('Malformed quarantine entry: $json');
    }
    return QuarantineEntry((file, check, symbol), value, issue as int?);
  }
}

/// The entries of the quarantine file [content] (a JSON list).
List<QuarantineEntry> parseQuarantine(String content) {
  final json = jsonDecode(content);
  if (json is! List<Object?>) {
    throw const FormatException('The quarantine is not a JSON list.');
  }
  return [for (final entry in json) QuarantineEntry.fromJson(entry)];
}

/// The quarantine file of [entries].
String encodeQuarantine(List<QuarantineEntry> entries) {
  final json = [for (final entry in entries) entry.toJson()];
  return '${const JsonEncoder.withIndent('  ').convert(json)}\n';
}

QuarantineKey _keyOf(Violation v) => (v.path, v.check, v.symbol);

/// The violations grouped by key.
Map<QuarantineKey, List<Violation>> _byKey(List<Violation> violations) {
  final groups = <QuarantineKey, List<Violation>>{};
  for (final violation in violations) {
    groups.putIfAbsent(_keyOf(violation), () => []).add(violation);
  }
  return groups;
}

/// The value under one key: the highest measure for [measuredChecks], the
/// number of occurrences for the others.
int _valueOf(List<Violation> group) =>
    measuredChecks.contains(group.first.check)
    ? group.map((v) => v.value).reduce((a, b) => a > b ? a : b)
    : group.length;

/// The quarantine rewritten from [violations]: one entry per key, keeping
/// the issue of the entries of [current]. Sorted by file, check, symbol.
List<QuarantineEntry> rewriteQuarantine(
  List<Violation> violations,
  List<QuarantineEntry> current,
) {
  final issues = {for (final entry in current) entry.key: entry.issue};
  final entries = [
    for (final MapEntry(:key, value: group) in _byKey(violations).entries)
      QuarantineEntry(key, _valueOf(group), issues[key]),
  ];
  return entries..sort((a, b) => _compareKeys(a.key, b.key));
}

int _compareKeys(QuarantineKey a, QuarantineKey b) {
  for (final (x, y) in [(a.$1, b.$1), (a.$2, b.$2), (a.$3, b.$3)]) {
    final order = x.compareTo(y);
    if (order != 0) return order;
  }
  return 0;
}

String _describe(QuarantineKey key) =>
    '${key.$1}  ${key.$2}${key.$3.isEmpty ? '' : '  ${key.$3}'}';

/// The failures of the quarantine rules (`guardrails.md`): a violation not
/// listed, a value that grows, an entry without an open issue among
/// [openIssues], a value that shrinks or disappears.
List<String> compareWithQuarantine(
  List<Violation> violations,
  List<QuarantineEntry> entries,
  Set<int> openIssues,
) {
  final groups = _byKey(violations);
  final listed = {for (final entry in entries) entry.key: entry};
  final failures = <String>[];
  for (final MapEntry(:key, value: group) in groups.entries) {
    final entry = listed[key];
    final value = _valueOf(group);
    if (entry == null) {
      failures.addAll(group.map((v) => 'Not in the quarantine: $v'));
    } else if (value > entry.value) {
      failures.add(
        'Grew from ${entry.value} to $value: ${_describe(key)}\n'
        '${group.map((v) => '    $v').join('\n')}',
      );
    }
  }
  for (final entry in entries) {
    final issue = entry.issue;
    if (issue == null) {
      failures.add('No issue set: ${_describe(entry.key)}');
    } else if (!openIssues.contains(issue)) {
      failures.add('Issue #$issue is not open: ${_describe(entry.key)}');
    }
    final group = groups[entry.key];
    final value = group == null ? 0 : _valueOf(group);
    if (value < entry.value) {
      failures.add(
        'Down from ${entry.value} to $value, lower or remove the entry: '
        '${_describe(entry.key)}',
      );
    }
  }
  return failures;
}
