import 'package:material_ui/material_ui.dart' hide Title;

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';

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
