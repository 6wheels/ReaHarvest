import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart' show joinPath;

import '../../l10n/app_localizations.dart';
import '../../state/navigation.dart';
import '../../state/providers.dart';
import '../../theme/app_theme.dart';
import '../shell/aurora.dart';
import '../common/formats.dart';
import '../kit/kit.dart';
import '../common/labels.dart';
import '../dialogs/report_dialog.dart';
import '../shell/status_trail.dart';
import '../to_sort/to_sort_page.dart';
import 'move_dialog.dart';
import 'title_tags.dart';

/// Title name with its first parent level (e.g. the artist) on the same
/// line, the other levels (e.g. the album) and the library below; stats of
/// the selected [version] on the right; status trail across the width.
class Header extends ConsumerWidget {
  const Header(this.title, this.version, {super.key});

  final Title? title;
  final Version? version;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final t = title;
    final levels = t == null
        ? const <String>[]
        : [for (final v in parentLevels(t)) levelValueLabel(l10n, v)];
    final below = t == null
        ? ''
        : [...levels.skip(1), ?libraryName(ref, t)].join(' · ');
    final leaf = levels.isEmpty ? '' : levels.first.toUpperCase();
    final v = version;
    final canMove =
        t != null &&
        !t.isReadOnly &&
        ((ref
                    .watch(indexedLibrariesProvider)[t.libraryId]
                    ?.layout
                    ?.levels
                    .length ??
                0) >
            1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.xl, Space.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (t != null) ...[
                Container(
                  width: Sizes.avatar,
                  height: Sizes.avatar,
                  padding: const EdgeInsets.all(Space.xxs),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(Radii.s),
                    border: Border.all(color: c.border),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.xs),
                    child: CustomPaint(
                      painter: AuroraPainter(
                        AuroraPalette.of(
                          t.id,
                          light:
                              Theme.of(context).brightness == Brightness.light,
                        ),
                        phase: 0,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Space.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: titleName(t),
                              style: text.headlineMedium?.copyWith(
                                fontWeight: Weights.bold,
                              ),
                            ),
                            if (levels.isNotEmpty)
                              TextSpan(
                                text: '$labelSeparator$leaf',
                                style: context.legend.copyWith(
                                  fontSize: context.type.caption.fontSize,
                                ),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (below.isNotEmpty)
                        Text(
                          below.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.legend,
                        ),
                      TitleTags(t, key: ValueKey(t.id)),
                    ],
                  ),
                ),
                if (v != null) ...[
                  const SizedBox(width: Space.l),
                  _Stat(
                    l10n.statLength,
                    v.length == null ? null : formatLength(v.length!),
                  ),
                  _Stat('BPM', v.tempo?.round().toString()),
                  _Stat(l10n.statTracks, v.trackCount?.toString()),
                  _Stat(l10n.statItems, v.itemCount?.toString()),
                  _Stat(l10n.statFx, v.plugins.length.toString()),
                  _Stat(
                    l10n.statMissing,
                    versionAlerts(ref, t, v).missing.length.toString(),
                  ),
                ],
              ],
            ],
          ),
          if (t != null) ...[
            const SizedBox(height: Space.m),
            StatusTrail(t.status, large: true),
            if (_titleIssues(ref, t) case final kinds when kinds.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Space.s),
                child: IssueLine(
                  labels: [for (final k in kinds) reportKindLabel(l10n, k)],
                  openLabel: l10n.openToSort,
                  onOpen: () => openToSort(
                    context,
                    focus: ((t.libraryId, t.source), t.path),
                  ),
                ),
              ),
            if (canMove)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    textStyle: context.type.small,
                  ),
                  icon: const Icon(
                    Icons.drive_file_move_outlined,
                    size: IconSize.m,
                  ),
                  onPressed: () => moveTitleFromUi(context, ref, t),
                  label: Text(l10n.moveTitle),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// Kinds of the issues of the candidate of [title] that do not target one
/// of its versions (its layout issues, #84), without repeats.
List<ReportKind> _titleIssues(WidgetRef ref, Title title) {
  final versions = {
    for (final v in title.versions) joinPath(title.path, v.fileName),
  };
  return {
    for (final i in ref.watch(
      titleIssuesProvider((title.libraryId, title.source, title.path)),
    ))
      if (!versions.contains(i.item.path)) i.kind,
  }.toList();
}

/// Figure of the header stats; a dash when unknown.
class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: Space.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            value ?? '—',
            style: context.readout.copyWith(
              fontSize: context.type.title.fontSize,
              fontWeight: Weights.medium,
              color: context.colors.text,
            ),
          ),
          Text(label.toUpperCase(), style: context.legend),
        ],
      ),
    );
  }
}
