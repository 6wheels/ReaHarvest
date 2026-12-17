import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../../state/reaper.dart';
import '../../state/report_paths.dart';
import '../../state/version_actions.dart';
import '../../theme/app_theme.dart';
import '../common/formats.dart';
import '../kit/kit.dart';
import '../common/labels.dart';
import '../common/project_actions.dart';
import '../versions/edit_version_dialog.dart';
import '../versions/version_ui_actions.dart';
import 'adopt_form.dart';
import 'history_view.dart';
import 'version_action_row.dart';
import 'version_heading.dart';
import 'version_detail_view.dart';
import 'version_issues.dart';

/// Selected version: details, actions, missing plugins, duplicates and
/// history.
class VersionPane extends ConsumerWidget {
  const VersionPane(
    this.title,
    this.version, {
    super.key,
    required this.onSelect,
    required this.onDuplicate,
  });

  final Title title;
  final Version version;

  /// Selects the version of this file name (after a rename).
  final ValueChanged<String> onSelect;

  /// Opens the new version dialog, a copy of this version chosen.
  final VoidCallback onDuplicate;

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final name = await showEditVersionDialog(context, ref, title, version);
    if (name != null) onSelect(name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final alerts = versionAlerts(ref, title, version);
    final status = title.statusOf(version);
    final m = version.metadata;
    final freeTree =
        ref.watch(indexedLibrariesProvider)[title.libraryId]?.isFreeTree ??
        true;
    final hasHistory = !freeTree && m != null;
    // A title of the repository is read only (#181).
    final readOnly = title.isReadOnly;
    final entry = ref
        .watch(settingsProvider.select((s) => s.libraries))
        .where((l) => l.id == title.libraryId)
        .firstOrNull;
    final reveal = ref.watch(fileRevealerProvider);
    return ListView(
      padding: const EdgeInsets.all(Space.xl),
      children: [
        VersionHeading(
          label: alerts.notAdopted
              ? version.displayPath
              : m == null
              ? versionName(version)
              : m.label,
          italic: alerts.notAdopted,
          notAdopted: alerts.notAdopted,
          onEdit: !freeTree && !readOnly && m != null
              ? () => _edit(context, ref)
              : null,
          onOpen: readOnly
              ? null
              : () => openVersionInReaper(context, ref, title, version),
        ),
        const SizedBox(height: Space.xxs),
        Text(
          versionDetails(
            ref,
            l10n,
            version,
            withLabel: false,
            withSize: version.folder != null,
          ),
          style: text.bodyMedium?.copyWith(color: c.muted),
        ),
        if (version.folder != null && version.sizes.isNotEmpty)
          Text(
            sizeBreakdown(l10n, version),
            style: text.bodySmall?.copyWith(color: c.muted),
          ),
        if (entry != null)
          Row(
            children: [
              Flexible(
                child: SelectableText(
                  versionPath(entry, title, version),
                  style: text.bodySmall?.copyWith(color: c.muted),
                ),
              ),
              if (reveal != null) ...[
                const SizedBox(width: Space.xs),
                IconButton(
                  tooltip: l10n.showInExplorer,
                  iconSize: IconSize.m,
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(),
                  padding: const EdgeInsets.all(Space.xs),
                  color: c.muted,
                  onPressed: () => reveal(versionPath(entry, title, version)),
                  icon: const Icon(Icons.folder_open_outlined),
                ),
              ],
            ],
          ),
        if (status != null || alerts.missing.isNotEmpty) ...[
          const SizedBox(height: Space.s),
          Wrap(
            spacing: Space.xs,
            runSpacing: Space.xs,
            children: [
              if (status != null)
                Pill(statusLabel(l10n, status), color: c.accent),
              if (alerts.missing.isNotEmpty)
                Pill(
                  l10n.missingPluginCount(alerts.missing.length),
                  color: context.colors.ledAmber,
                ),
            ],
          ),
        ],
        if (alerts.notAdopted && !readOnly) ...[
          const SizedBox(height: Space.l),
          Adopt(title, version),
        ],
        if (!readOnly) ...[
          const SizedBox(height: Space.m),
          VersionActionRow(
            status: status,
            onDuplicate: freeTree ? null : onDuplicate,
            onStatus: (s) =>
                setVersionStatusFromUi(context, ref, title, version, s),
            onBackup: hasHistory
                ? () => backupVersionFromUi(context, ref, title, version)
                : null,
            onTrash: () => deleteVersionFromUi(context, ref, title, version),
            onKeepOnly: !freeTree && versionFolderCount(title) > 1
                ? () => keepOnlyVersionsFromUi(context, ref, title, version)
                : null,
          ),
        ],
        VersionIssues(title, version),
        if (entry != null) ...[
          const SizedBox(height: Space.l),
          VersionDetailView(versionPath(entry, title, version)),
        ],
        if (alerts.missing.isNotEmpty) ...[
          const SizedBox(height: Space.l),
          SectionLabel(l10n.filterMissingPlugins),
          const SizedBox(height: Space.xs),
          for (final plugin in alerts.missing)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.xxs),
              child: Row(
                children: [
                  Icon(
                    Icons.extension_off_outlined,
                    size: IconSize.m,
                    color: context.colors.ledAmber,
                  ),
                  const SizedBox(width: Space.s),
                  Expanded(child: Text(plugin.name, style: text.bodyMedium)),
                ],
              ),
            ),
        ],
        if (alerts.duplicates.isNotEmpty) ...[
          const SizedBox(height: Space.l),
          Text(
            l10n.duplicateOf(
              [
                for (final (t, v) in alerts.duplicates)
                  t.id == title.id
                      ? v.displayPath
                      : '${titleName(t)}/${v.displayPath}',
              ].join(', '),
            ),
            style: text.bodyMedium?.copyWith(color: context.colors.ledAmber),
          ),
          if (!readOnly)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.call_split_rounded, size: IconSize.l),
                onPressed: () => runProjectChange(
                  context,
                  ref,
                  () => ref
                      .read(versionActionsProvider)
                      .separateDuplicate(title, version),
                ),
                label: Text(l10n.separateDuplicate),
              ),
            ),
        ],
        if (hasHistory) ...[
          const SizedBox(height: Space.l),
          SectionLabel(l10n.history),
          const SizedBox(height: Space.xs),
          History(title, version),
        ],
      ],
    );
  }
}
