import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/tasks.dart';
import '../kit/kit.dart';
import 'tasks_zone.dart';

/// Width of the popup.
const _width = 360.0;

/// The popup of [task]: its label, its progress with its step (or its
/// waiting) and the detail of the step, and Cancel ([onCancel]).
class ProgressPopup extends ConsumerWidget {
  const ProgressPopup(this.task, {required this.onCancel, super.key});

  final BackgroundTask task;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final action = taskAction(context, ref, task, onCancel: onCancel);
    return AlertDialog(
      title: Text(task.label(l10n)),
      content: SizedBox(
        width: _width,
        child: StepProgress(
          taskProgress(task),
          // A line kept for the step: the popup does not jump when it comes.
          step: taskStep(task, l10n) ?? '',
          detail: taskDetail(task, l10n),
        ),
      ),
      actions: [?action],
    );
  }
}
