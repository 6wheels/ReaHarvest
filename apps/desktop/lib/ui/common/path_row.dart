import 'form_row.dart';

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';

/// A path shown with a "Choose…" button and, when [onReset] is set, a
/// reset-to-default button.
class PathRow extends StatelessWidget {
  const PathRow({
    super.key,
    required this.label,
    required this.value,
    required this.placeholder,
    required this.onChoose,
    this.onReset,
  });

  final String label;
  final String? value;
  final String placeholder;
  final VoidCallback onChoose;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final style = Theme.of(context).textTheme.bodyMedium;
    final path = value;
    return FormRow(
      label: label,
      child: Row(
        children: [
          Expanded(
            child: path == null
                ? Text(placeholder, style: style?.copyWith(color: c.muted))
                : Tooltip(
                    message: path,
                    child: Text(
                      path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
          ),
          if (onReset case final reset?)
            IconButton(
              tooltip: l10n.resetToDefault,
              // As high as the "Choose…" button next to it.
              style: IconButton.styleFrom(
                fixedSize: const Size.square(Sizes.field),
              ),
              icon: const Icon(Icons.restart_alt_rounded),
              onPressed: reset,
            ),
          const SizedBox(width: Space.xs),
          OutlinedButton(onPressed: onChoose, child: Text(l10n.choose)),
        ],
      ),
    );
  }
}
