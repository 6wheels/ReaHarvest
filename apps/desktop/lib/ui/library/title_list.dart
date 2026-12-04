import 'title_row.dart';
import 'name_cell.dart';
import 'cell_text.dart';

import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../state/navigation.dart';
import '../../state/providers.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../common/labels.dart';
import '../common/layout_labels.dart';
import 'overview.dart';
import '../shell/status_trail.dart';
import 'title_actions.dart';

/// Id of a column of the list: a fixed one, or `level:<key>`.
typedef _ColumnId = String;

const _name = 'name';
const _versions = 'versions';
const _tempo = 'tempo';
const _status = 'status';
const _tags = 'tags';
const _modified = 'modified';
const _levelPrefix = 'level:';

typedef _Column = ({_ColumnId id, String label, int flex, bool end});

/// Layout level of [key] in the libraries, else a level named after it.
LayoutLevel levelOf(Iterable<Library> libraries, String key) {
  for (final library in libraries) {
    for (final level in library.layout?.levels ?? const <LayoutLevel>[]) {
      if (level.key == key) return level;
    }
  }
  return LayoutLevel(key);
}

/// Dense table of titles, sortable by column (SPEC §5.2).
class TitleList extends ConsumerStatefulWidget {
  const TitleList(this.titles, {super.key});

  final List<Title> titles;

  @override
  ConsumerState<TitleList> createState() => _TitleListState();
}

class _TitleListState extends ConsumerState<TitleList> {
  /// Null keeps the search order (best match first).
  _ColumnId? _sortBy;
  var _ascending = true;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final libraries = ref.watch(indexedLibrariesProvider).values;
    final showTags = ref.watch(settingsProvider.select((s) => s.showTags));
    // One column per non-leaf level of the layouts, in order of appearance.
    final levelKeys = <String>{};
    for (final library in libraries) {
      final levels = library.layout?.levels ?? const <LayoutLevel>[];
      if (levels.length > 1) {
        levelKeys.addAll(levels.take(levels.length - 1).map((l) => l.key));
      }
    }
    final columns = <_Column>[
      (id: _name, label: l10n.columnName, flex: 5, end: false),
      for (final key in levelKeys)
        (
          id: '$_levelPrefix$key',
          label: layoutLevelLabel(l10n, levelOf(libraries, key)),
          flex: 3,
          end: false,
        ),
      (id: _versions, label: l10n.versions, flex: 2, end: true),
      (id: _tempo, label: l10n.columnBpm, flex: 1, end: true),
      (id: _status, label: l10n.filterStatus, flex: 2, end: false),
      if (showTags) (id: _tags, label: l10n.columnTags, flex: 3, end: false),
      (id: _modified, label: l10n.columnModified, flex: 2, end: true),
    ];
    final flexes = [for (final column in columns) column.flex];
    final titles = [...widget.titles];
    if (_sortBy case final column?) {
      titles.sort((a, b) {
        return _compare(column, a, b, _ascending);
      });
    }
    final selected = ref.watch(overviewProvider);

    Widget cell(_ColumnId id, Title t) => switch (id) {
      _name => NameCell(t),
      _versions => CellText('${t.versions.length}', end: true),
      _tempo => CellText('${tempoOf(t) ?? ''}', end: true),
      _status => Padding(
        padding: const EdgeInsets.fromLTRB(Space.sm, Space.md, Space.sm, 0),
        child: StatusTrail(t.status),
      ),
      _tags => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.sm),
        child: Align(alignment: Alignment.centerLeft, child: TagLine(t.tags)),
      ),
      _modified => CellText(shortDate(l10n, lastModified(t)), end: true),
      _ => CellText(
        levelValueLabel(
          l10n,
          _levelValue(t, id.substring(_levelPrefix.length)),
        ),
      ),
    };

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          child: _Row(
            trailing: true,
            flexes: flexes,
            cells: [
              for (final column in columns)
                _HeaderCell(
                  label: column.label,
                  end: column.end,
                  sorted: _sortBy == column.id ? _ascending : null,
                  onTap: () => setState(() {
                    if (_sortBy != column.id) {
                      _sortBy = column.id;
                      _ascending = true;
                    } else if (_ascending) {
                      _ascending = false;
                    } else {
                      _sortBy = null;
                    }
                  }),
                ),
            ],
          ),
        ),
        Divider(height: Sizes.hairline, color: c.border),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              Space.xl,
              Space.xs,
              Space.xl,
              libraryBottomPadding(overviewOpen: selected != null),
            ),
            itemCount: titles.length,
            itemExtent: 40,
            itemBuilder: (context, i) {
              final t = titles[i];
              return TitleRow(
                key: ValueKey(t.id),
                title: t,
                selected: selected == t.id,
                child: _Row(
                  flexes: flexes,
                  cells: [for (final column in columns) cell(column.id, t)],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Value of the non-leaf level [key] of [t]; blank without it.
  static String _levelValue(Title t, String key) =>
      t.levels.keys.lastOrNull == key ? '' : t.levels[key] ?? '';

  /// Order of [a] and [b] by [column]; the empty values (no BPM, status or
  /// date) come last in both directions.
  static int _compare(_ColumnId column, Title a, Title b, bool ascending) {
    final direction = ascending ? 1 : -1;
    int text(String x, String y) =>
        direction * x.toLowerCase().compareTo(y.toLowerCase());
    int nullable<T extends Comparable<Object>>(T? x, T? y) => x == null
        ? (y == null ? 0 : 1)
        : (y == null ? -1 : direction * x.compareTo(y));
    return switch (column) {
      _name => text(titleName(a), titleName(b)),
      _versions => direction * a.versions.length.compareTo(b.versions.length),
      _tempo => nullable(tempoOf(a), tempoOf(b)),
      _status => nullable(
        a.status == null ? null : Title.defaultStatuses.indexOf(a.status!),
        b.status == null ? null : Title.defaultStatuses.indexOf(b.status!),
      ),
      _tags => text(a.tags.join(','), b.tags.join(',')),
      _modified => nullable(lastModified(a), lastModified(b)),
      _ => text(
        _levelValue(a, column.substring(_levelPrefix.length)),
        _levelValue(b, column.substring(_levelPrefix.length)),
      ),
    };
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.cells,
    required this.flexes,
    this.trailing = false,
  });

  final List<Widget> cells;

  /// Widths of the cells, shared by the header and the rows.
  final List<int> flexes;

  /// Leaves room for the row actions (header).
  final bool trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, cell) in cells.indexed)
        Expanded(flex: flexes[i], child: cell),
      if (trailing) const SizedBox(width: titleActionsWidth + Space.s),
    ],
  );
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell({
    required this.label,
    required this.end,
    this.sorted,
    required this.onTap,
  });

  final String label;

  /// Right-aligned, like its figures.
  final bool end;

  /// Ascending (true), descending (false) or not sorted (null).
  final bool? sorted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return PressableSurface(
      radius: 0,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: Space.s,
          horizontal: Space.sm,
        ),
        child: Row(
          mainAxisAlignment: end
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            Flexible(
              child: Text(
                label.toUpperCase(),
                overflow: TextOverflow.ellipsis,
                style: context.legend.copyWith(
                  color: sorted == null ? c.muted : c.text,
                ),
              ),
            ),
            if (sorted case final ascending?)
              Icon(
                ascending
                    ? Icons.arrow_upward_rounded
                    : Icons.arrow_downward_rounded,
                size: IconSize.xs,
                color: c.text,
              ),
          ],
        ),
      ),
    );
  }
}
