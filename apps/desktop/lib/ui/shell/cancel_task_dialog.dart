import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';

/// Confirmation of the cancel of a foreground task: pops true to stop it,
/// false to keep it running.
class CancelTaskDialog extends StatelessWidget {
  const CancelTaskDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.taskCancelTitle),
      content: Text(l10n.taskCancelBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.taskKeepRunning),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.taskStop),
        ),
      ],
    );
  }
}
