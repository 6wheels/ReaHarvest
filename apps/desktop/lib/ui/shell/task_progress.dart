import 'package:material_ui/material_ui.dart';

import '../../state/tasks.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import 'tasks_zone.dart';

/// Progress of a running [task] and its readout; empty while it waits.
class TaskProgress extends StatelessWidget {
  const TaskProgress(this.task, {super.key});

  final BackgroundTask task;

  @override
  Widget build(BuildContext context) {
    final progress = task.isQueued ? 0.0 : task.progress;
    return Row(
      children: [
        Expanded(child: Meter(progress)),
        const SizedBox(width: Space.s),
        SizedBox(
          width: percentWidth,
          child: Text(
            progress == null
                ? '---'
                : '${(progress * 100).round()}%'.padLeft(4),
            textAlign: TextAlign.end,
            style: context.readout.copyWith(color: context.colors.text),
          ),
        ),
      ],
    );
  }
}
