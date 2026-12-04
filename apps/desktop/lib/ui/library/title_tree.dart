import 'title_row.dart';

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
import 'title_list.dart';
import 'name_cell.dart';
import 'cell_text.dart';

/// Titles grouped by library, then by the levels above the title (SPEC
/// §5.2: Artist → Album → Title). Groups can be collapsed.
class TitleTree extends ConsumerStatefulWidget {
  const TitleTree(this.titles, {super.key});

  final List<Title> titles;

  @override
  ConsumerState<TitleTree> createState() => _TitleTreeState();
}

typedef _TreeRow = ({
  String key,
  int depth,
  String? group,
  Title? title,
  String? count,
});

/// Width of the versions and of the status columns of the tree rows, so that
/// they line up on every row.
const _versionsWidth = 120.0;
const _statusWidth = 200.0;

class _TitleTreeState extends ConsumerState<TitleTree> {
  final _collapsed = <String>{};

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final libraries = {
      for (final l in ref.watch(settingsProvider.select((s) => s.libraries)))
        l.id: l.displayName,
    };
    final byLibrary = {for (final t in widget.titles) t.libraryId: <Title>[]};
    for (final t in widget.titles) {
      byLibrary[t.libraryId]!.add(t);
    }
    final levelLibraries = ref.watch(indexedLibrariesProvider).values;
    final showTags = ref.watch(settingsProvider.select((s) => s.showTags));
    final counts = _childCounts(byLibrary, l10n, levelLibraries);
    final rows = <_TreeRow>[];
    final rootDepth = byLibrary.length > 1 ? 1 : 0;
    for (final MapEntry(key: id, value: titles) in byLibrary.entries) {
      if (rootDepth == 1) {
        rows.add((
          key: id,
          depth: 0,
          group: libraries[id] ?? id,
          title: null,
          count: counts[id],
        ));
        if (_collapsed.contains(id)) continue;
      }
      titles.sort((a, b) {
        final pa = [...parentLevels(a), titleName(a)].join('\u0000');
        final pb = [...parentLevels(b), titleName(b)].join('\u0000');
        return pa.toLowerCase().compareTo(pb.toLowerCase());
      });
      var open = <String>[];
      for (final t in titles) {
        final groups = parentLevels(t);
        var common = 0;
        while (common < open.length &&
            common < groups.length &&
            open[common] == groups[common]) {
          common++;
        }
        open = [...groups];
        for (var d = common; d < groups.length; d++) {
          final key = '$id/${groups.take(d + 1).join('/')}';
          if (_isHidden(key)) break;
          rows.add((
            key: key,
            depth: rootDepth + d,
            group: levelValueLabel(l10n, groups[d]),
            title: null,
            count: counts[key],
          ));
        }
        final key = '$id/${[...groups, t.id].join('/')}';
        if (!_isHidden(key)) {
          rows.add((
            key: key,
            depth: rootDepth + groups.length,
            group: null,
            title: t,
            count: null,
          ));
        }
      }
    }
    final selected = ref.watch(overviewProvider);

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
        Space.xl,
        0,
        Space.xl,
        libraryBottomPadding(overviewOpen: selected != null),
      ),
      itemCount: rows.length,
      itemExtent: 36,
      itemBuilder: (context, i) {
        final row = rows[i];
        final indent = Space.l * row.depth;
        if (row.title case final t?) {
          return TitleRow(
            key: ValueKey(row.key),
            title: t,
            selected: selected == t.id,
            child: Padding(
              padding: EdgeInsets.only(left: indent + Space.l),
              child: Row(
                children: [
                  Expanded(
                    child: NameCell(t, tags: showTags ? t.tags : const []),
                  ),
                  SizedBox(
                    width: _versionsWidth,
                    child: CellText(
                      l10n.versionCount(t.versions.length),
                      end: true,
                    ),
                  ),
                  SizedBox(
                    width: _statusWidth,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.sm,
                        Space.md,
                        Space.sm,
                        0,
                      ),
                      child: StatusTrail(t.status),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        final collapsed = _collapsed.contains(row.key);
        return PressableSurface(
          key: ValueKey(row.key),
          radius: Radii.xs,
          onTap: () => setState(
            () => collapsed
                ? _collapsed.remove(row.key)
                : _collapsed.add(row.key),
          ),
          child: Padding(
            padding: EdgeInsets.only(left: indent),
            child: Row(
              children: [
                Disclosure(collapsed ? Disclosure.right : Disclosure.down),
                const SizedBox(width: Space.xs),
                Expanded(
                  child: Text(
                    row.group!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.legend.copyWith(color: c.text),
                  ),
                ),
                SizedBox(
                  width: _versionsWidth,
                  child: CellText(row.count ?? '', end: true),
                ),
                // Where the status and the row actions are on a title.
                const SizedBox(
                  width: _statusWidth + titleActionsWidth + Space.s,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Count of the children of every group, by its row key: the library, then
  /// each level group; labelled with the name of the level below it.
  static Map<String, String> _childCounts(
    Map<LibraryId, List<Title>> byLibrary,
    AppLocalizations l10n,
    Iterable<Library> libraries,
  ) {
    final children = <String, Set<String>>{};
    final childLevel = <String, String>{};
    for (final MapEntry(key: id, value: titles) in byLibrary.entries) {
      for (final t in titles) {
        final groups = parentLevels(t);
        final keys = [
          for (final e in t.levels.entries)
            if (e.value.isNotEmpty) e.key,
        ];
        // The library is above the first level; a group, above the next.
        for (var d = -1; d < groups.length; d++) {
          final group = d < 0 ? id : '$id/${groups.take(d + 1).join('/')}';
          final child = d + 1 < groups.length ? groups[d + 1] : '\u0000${t.id}';
          children
              .putIfAbsent(group, () => {})
              .add('${groups.take(d + 2).join('/')}/$child');
          if (keys.isNotEmpty) {
            childLevel[group] = keys[(d + 1).clamp(0, keys.length - 1)];
          }
        }
      }
    }
    return {
      for (final MapEntry(key: group, value: set) in children.entries)
        if (childLevel[group] case final key?)
          group: levelCountLabel(l10n, levelOf(libraries, key), set.length),
    };
  }

  /// Whether a parent group of [key] is collapsed.
  bool _isHidden(String key) {
    for (var i = key.lastIndexOf('/'); i > 0; i = key.lastIndexOf('/', i - 1)) {
      if (_collapsed.contains(key.substring(0, i))) return true;
    }
    return false;
  }
}
