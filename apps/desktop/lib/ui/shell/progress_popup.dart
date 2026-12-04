import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/tasks.dart';
import '../../theme/app_theme.dart';
import 'task_progress.dart';
import 'tasks_zone.dart';

/// Width of the popup.
const _width = 360.0;

/// The popup of [task]: its label, its step or its waiting, its progress
/// and Cancel ([onCancel]).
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              taskStep(task, l10n) ?? '',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.colors.muted),
            ),
            const SizedBox(height: Space.s),
            TaskProgress(task),
          ],
        ),
      ),
      actions: [?action],
    );
  }
}
