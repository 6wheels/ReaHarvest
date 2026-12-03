import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../labels.dart';

/// Heading of the version pane: its [label] (its folder name in [italic]
/// with a "Not adopted" badge when not adopted), a pencil button right next
/// to it when [onEdit] is set, and "Open in REAPER" on the right, a bit
/// larger than the other actions, when [onOpen] is set.
class VersionHeading extends StatelessWidget {
  const VersionHeading({
    super.key,
    required this.label,
    this.italic = false,
    this.notAdopted = false,
    this.onEdit,
    this.onOpen,
  });

  final String label;
  final bool italic;
  final bool notAdopted;
  final VoidCallback? onEdit;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontStyle: italic ? FontStyle.italic : null),
                ),
              ),
              if (notAdopted) ...[
                const SizedBox(width: Space.m),
                Pill(l10n.notAdopted, color: c.muted),
              ],
              if (onEdit != null) ...[
                const SizedBox(width: Space.xs),
                IconButton(
                  tooltip: l10n.editVersion,
                  color: c.muted,
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ],
          ),
        ),
        if (onOpen != null) ...[
          const SizedBox(width: Space.m),
          FilledButton.icon(
            icon: const ReaperIcon(),
            onPressed: onOpen,
            label: Text(l10n.openInReaper),
          ),
        ],
      ],
    );
  }
}

/// Actions of the version pane in plain sight, small, in this order:
/// duplicate, change status, create a backup point, move to the trash and
/// keep only these versions, the last two in the danger color. An action
/// without callback is not shown.
class VersionActionRow extends StatelessWidget {
  const VersionActionRow({
    super.key,
    required this.status,
    this.onDuplicate,
    this.onStatus,
    this.onBackup,
    this.onTrash,
    this.onKeepOnly,
  });

  /// Status of the version; null when not set.
  final String? status;
  final VoidCallback? onDuplicate;

  /// Sets the status of the version, null to clear it.
  final ValueChanged<String?>? onStatus;
  final VoidCallback? onBackup;
  final VoidCallback? onTrash;
  final VoidCallback? onKeepOnly;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final danger = Theme.of(context).colorScheme.error;
    ButtonStyle small([Color? color]) => TextButton.styleFrom(
      foregroundColor: color,
      visualDensity: VisualDensity.compact,
      textStyle: context.type.small,
    );
    Widget action(
      IconData icon,
      String label,
      VoidCallback onPressed, [
      Color? color,
    ]) => TextButton.icon(
      style: small(color),
      icon: Icon(icon, size: IconSize.m),
      onPressed: onPressed,
      label: Text(label),
    );
    final setStatus = onStatus;
    return Wrap(
      spacing: Space.xs,
      runSpacing: Space.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (onDuplicate case final onDuplicate?)
          action(Icons.copy_rounded, l10n.duplicateVersion, onDuplicate),
        if (setStatus != null)
          MenuAnchor(
            menuChildren: [
              for (final s in {...Title.defaultStatuses, ?status})
                MenuItemButton(
                  trailingIcon: s == status
                      ? const ChoiceLight(checked: true)
                      : null,
                  onPressed: () => setStatus(s),
                  child: Text(statusLabel(l10n, s)),
                ),
              MenuItemButton(
                onPressed: status == null ? null : () => setStatus(null),
                child: Text(l10n.noStatus),
              ),
            ],
            builder: (context, controller, _) => action(
              Icons.flag_outlined,
              l10n.changeStatus,
              () => controller.isOpen ? controller.close() : controller.open(),
            ),
          ),
        if (onBackup case final onBackup?)
          action(Icons.bookmark_add_outlined, l10n.createBackup, onBackup),
        if (onTrash case final onTrash?)
          action(
            Icons.delete_outline_rounded,
            l10n.deleteVersion,
            onTrash,
            danger,
          ),
        if (onKeepOnly case final onKeepOnly?)
          action(
            Icons.filter_1_rounded,
            l10n.keepOnlyVersion,
            onKeepOnly,
            danger,
          ),
      ],
    );
  }
}
