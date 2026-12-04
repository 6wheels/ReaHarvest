import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../common/formats.dart';
import '../kit/kit.dart';
import '../common/labels.dart';

/// Widest the sections grow.
const _maxWidth = 720.0;

/// A library as the statistics name it.
typedef StatisticsLibrary = ({String name, LibraryMode? mode});

/// Sections of the statistics page (SPEC §5.2): overview, libraries (when
/// [libraries] is set, i.e. all libraries are counted), statuses, largest
/// items and missing plugins. A title or a version opens its detail through
/// [onOpenTitle].
class StatisticsView extends StatelessWidget {
  const StatisticsView({
    super.key,
    required this.stats,
    required this.onOpenTitle,
    required this.onMissingPlugins,
    this.libraries,
  });

  final LibraryStatistics stats;

  /// Name and mode of every library; null in the scope of one library.
  final Map<LibraryId, StatisticsLibrary>? libraries;

  final ValueChanged<NodeId> onOpenTitle;

  /// Applies the "missing plugins" filter of the library.
  final VoidCallback onMissingPlugins;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (stats.titles == 0) {
      return Center(
        child: Text(
          l10n.statsEmpty,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    final libraries = this.libraries;
    final mostVersions = stats.mostVersions;
    final mostItems = stats.mostItems;
    final byStatus = stats.byStatus;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: ListView(
          padding: const EdgeInsets.all(Space.xl),
          children: [
            _Section(l10n.statsOverview, [
              Wrap(
                spacing: Space.xl,
                runSpacing: Space.m,
                children: [
                  _Figure(l10n.statsTitles, '${stats.titles}'),
                  _Figure(l10n.statsVersions, '${stats.versions}'),
                  _Figure(
                    l10n.statsVersionsAverage,
                    stats.averageVersions.toStringAsFixed(1),
                  ),
                  _Figure(l10n.statsBackups, '${stats.backups}'),
                  _Figure(l10n.statsSize, formatSize(stats.size)),
                  _Figure(l10n.statsReclaimable, formatSize(stats.reclaimable)),
                ],
              ),
              if (mostVersions != null)
                _Line(
                  label:
                      '${l10n.statsVersionsMax} · '
                      '${titleName(mostVersions.title)}',
                  value: l10n.statsVersionCount(mostVersions.count),
                  onTap: () => onOpenTitle(mostVersions.title.id),
                ),
            ]),
            if (libraries != null)
              _Section(l10n.statsLibraries, [
                for (final row in stats.libraries)
                  _Line(
                    label: _libraryLabel(l10n, libraries, row.library),
                    value:
                        '${l10n.statsTitleCount(row.titles)} · '
                        '${l10n.statsVersionCount(row.versions)} · '
                        '${formatSize(row.size)}',
                  ),
              ]),
            _Section(l10n.statsStatuses, [
              for (final MapEntry(:key, :value) in byStatus.entries)
                _Line(label: statusLabel(l10n, key), value: '$value'),
              _Line(label: l10n.statsNoStatus, value: '${stats.withoutStatus}'),
              _Line(label: l10n.statsDone, value: '${stats.done}'),
              _Line(label: l10n.statsNotDone, value: '${stats.notDone}'),
            ]),
            _Section(l10n.statsLargest, [
              _Heading(l10n.statsLargestVersions),
              for (final (:title, :version) in stats.largestVersions)
                _Line(
                  label: '${_versionName(version)} · ${titleName(title)}',
                  value: formatSize(version.size),
                  onTap: () => onOpenTitle(title.id),
                ),
              _Heading(l10n.statsLargestTitles),
              for (final (:title, :size) in stats.largestTitles)
                _Line(
                  label: titleName(title),
                  value: formatSize(size),
                  onTap: () => onOpenTitle(title.id),
                ),
              _Heading(l10n.statsLargestAssets),
              for (final (:title, :path, :size) in stats.largestAssets)
                _Line(
                  label: '$path · ${titleName(title)}',
                  value: formatSize(size),
                  onTap: () => onOpenTitle(title.id),
                ),
              if (mostItems != null)
                _Line(
                  label:
                      '${l10n.statsMostItems} · ${titleName(mostItems.title)}',
                  value: l10n.statsItems(mostItems.count),
                  onTap: () => onOpenTitle(mostItems.title.id),
                ),
              if (mostVersions != null)
                _Line(
                  label:
                      '${l10n.statsVersionsMax} · '
                      '${titleName(mostVersions.title)}',
                  value: l10n.statsVersionCount(mostVersions.count),
                  onTap: () => onOpenTitle(mostVersions.title.id),
                ),
            ]),
            _Section(l10n.statsPlugins, [
              if (stats.missingPlugins.isEmpty)
                Text(
                  l10n.statsNoMissingPlugins,
                  style: Theme.of(context).textTheme.bodyMedium,
                )
              else ...[
                for (final (:plugin, :titles) in stats.missingPlugins)
                  _Line(
                    label: plugin.name,
                    value: l10n.statsTitleCount(titles),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Pill(
                    l10n.statsShowTitles,
                    onPressed: onMissingPlugins,
                  ),
                ),
              ],
            ]),
          ],
        ),
      ),
    );
  }

  static String _versionName(Version v) {
    final label = v.metadata?.label ?? '';
    return label.isEmpty ? v.folder ?? v.fileName : label;
  }

  static String _libraryLabel(
    AppLocalizations l10n,
    Map<LibraryId, StatisticsLibrary> libraries,
    LibraryId id,
  ) {
    final library = libraries[id];
    if (library == null) return id.value;
    final mode = library.mode;
    return mode == null
        ? library.name
        : '${library.name} · ${modeLabel(l10n, mode)}';
  }
}

class _Section extends StatelessWidget {
  const _Section(this.label, this.children);

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.s,
      children: [SectionLabel(label), ...children],
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.s),
    child: Text(label, style: Theme.of(context).textTheme.titleSmall),
  );
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label.toUpperCase(), style: context.legend),
      Text(value, style: Theme.of(context).textTheme.titleMedium),
    ],
  );
}

/// A label and its value on one line; opens something when [onTap] is set.
class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.bodyMedium;
    return PressableSurface(
      onTap: onTap,
      dimDisabled: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s,
          vertical: Space.xs,
        ),
        child: Row(
          spacing: Space.m,
          children: [
            Expanded(
              child: Text(label, style: text, overflow: TextOverflow.ellipsis),
            ),
            Text(value, style: text?.copyWith(color: context.colors.muted)),
          ],
        ),
      ),
    );
  }
}
