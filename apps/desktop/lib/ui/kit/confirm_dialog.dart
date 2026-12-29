import 'package:material_ui/material_ui.dart';

import 'busy_label.dart';

/// Asks to confirm [action]: [title] and [content], then the buttons
/// [cancel] and [action]. While [busy], the button of [action] shows its
/// progress and neither button acts.
class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog({
    required this.title,
    required this.content,
    required this.action,
    required this.cancel,
    required this.onConfirm,
    required this.onCancel,
    this.danger = false,
    this.busy = false,
    super.key,
  });

  final String title;
  final String content;

  /// Labels of the buttons.
  final String action;
  final String cancel;

  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  /// Gives the button of [action] the danger style, as for a permanent
  /// deletion.
  final bool danger;

  /// Whether the confirmed action runs.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(title),
      content: Text(content),
      actions: [
        TextButton(onPressed: busy ? null : onCancel, child: Text(cancel)),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: busy ? null : onConfirm,
          child: BusyLabel(action, busy: busy),
        ),
      ],
    );
  }
}
