import 'package:reaharvest_lints/src/architecture/quarantine.dart';
import 'package:reaharvest_lints/src/architecture/violation.dart';
import 'package:test/test.dart';

Violation _v(
  String check, {
  String path = 'a.dart',
  String symbol = 's',
  int value = 1,
  int line = 1,
}) => Violation(
  path: path,
  line: line,
  check: check,
  symbol: symbol,
  value: value,
  limit: 0,
);

QuarantineEntry _entry(
  String check, {
  String path = 'a.dart',
  String symbol = 's',
  int value = 1,
  int? issue = 361,
}) => QuarantineEntry((path, check, symbol), value, issue);

const _open = {361};

void main() {
  group('compareWithQuarantine', () {
    test('no violation and no entry pass', () {
      expect(compareWithQuarantine([], [], _open), isEmpty);
    });

    test('a violation not listed fails, each occurrence printed', () {
      final failures = compareWithQuarantine(
        [_v('ui-then', line: 3), _v('ui-then', line: 7)],
        [],
        _open,
      );
      expect(failures, [
        'Not in the quarantine: a.dart:3  ui-then  s  value 1 (limit 0)',
        'Not in the quarantine: a.dart:7  ui-then  s  value 1 (limit 0)',
      ]);
    });

    test('a listed violation with its value passes', () {
      expect(
        compareWithQuarantine(
          [_v('function-lines', value: 60), _v('ui-then'), _v('ui-then')],
          [_entry('function-lines', value: 60), _entry('ui-then', value: 2)],
          _open,
        ),
        isEmpty,
      );
    });

    test('an entry without an open issue fails', () {
      final failures = compareWithQuarantine(
        [_v('ui-then'), _v('ui-then', symbol: 't')],
        [
          _entry('ui-then', issue: null),
          _entry('ui-then', symbol: 't', issue: 9),
        ],
        _open,
      );
      expect(failures, [
        'No issue set: a.dart  ui-then  s',
        'Issue #9 is not open: a.dart  ui-then  t',
      ]);
    });

    test('a value that grows fails', () {
      final measured = compareWithQuarantine(
        [_v('nesting', value: 6, line: 4)],
        [_entry('nesting', value: 5)],
        _open,
      );
      expect(measured, [
        'Grew from 5 to 6: a.dart  nesting  s\n'
            '    a.dart:4  nesting  s  value 6 (limit 0)',
      ]);
      final counted = compareWithQuarantine(
        [_v('ui-then'), _v('ui-then')],
        [_entry('ui-then')],
        _open,
      );
      expect(counted.single, startsWith('Grew from 1 to 2'));
    });

    test('a value that shrinks or disappears fails until lowered', () {
      expect(
        compareWithQuarantine(
          [_v('file-lines', symbol: '', value: 450)],
          [
            _entry('file-lines', symbol: '', value: 500),
            _entry('ui-then', path: 'b.dart'),
          ],
          _open,
        ),
        [
          'Down from 500 to 450, lower or remove the entry: a.dart  file-lines',
          'Down from 1 to 0, lower or remove the entry: b.dart  ui-then  s',
        ],
      );
    });

    test('a measure keeps the highest value under one key', () {
      expect(
        compareWithQuarantine(
          [_v('function-lines', value: 52), _v('function-lines', value: 60)],
          [_entry('function-lines', value: 60)],
          _open,
        ),
        isEmpty,
      );
    });
  });

  group('rewriteQuarantine', () {
    test('one entry per key, sorted, keeping the issues', () {
      final entries = rewriteQuarantine(
        [
          _v('ui-then', path: 'b.dart'),
          _v('ui-then', path: 'b.dart'),
          _v('nesting', path: 'b.dart', value: 5),
          _v('nesting', path: 'b.dart', value: 7),
          _v('file-lines', path: 'a.dart', symbol: '', value: 500),
          _v('ui-then', path: 'a.dart', symbol: 'z'),
          _v('ui-then', path: 'a.dart', symbol: 'y'),
        ],
        [_entry('ui-then', path: 'b.dart', issue: 377), _entry('gone')],
      );
      expect(
        [
          for (final e in entries)
            '${e.key.$1} ${e.key.$2} ${e.key.$3} ${e.value} ${e.issue}',
        ],
        [
          'a.dart file-lines  500 null',
          'a.dart ui-then y 1 null',
          'a.dart ui-then z 1 null',
          'b.dart nesting s 7 null',
          'b.dart ui-then s 2 377',
        ],
      );
    });
  });

  group('file format', () {
    test('entries survive a round trip, the empty symbol omitted', () {
      final entries = [
        _entry('file-lines', symbol: '', value: 500),
        _entry('ui-then', issue: null),
      ];
      final content = encodeQuarantine(entries);
      expect(content, endsWith(']\n'));
      expect(content, isNot(contains('"symbol": ""')));
      final back = parseQuarantine(content);
      expect(
        [for (final e in back) e.toJson()],
        [for (final e in entries) e.toJson()],
      );
    });

    test('a malformed file is refused', () {
      for (final content in [
        '{}',
        '[1]',
        '[{"file": "a", "check": "c", "value": "1"}]',
        '[{"file": "a", "check": "c", "value": 1, "issue": "x"}]',
        '[{"check": "c", "value": 1}]',
      ]) {
        expect(
          () => parseQuarantine(content),
          throwsFormatException,
          reason: content,
        );
      }
    });
  });
}
