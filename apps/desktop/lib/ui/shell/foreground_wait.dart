import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/tasks.dart';
import 'foreground_task_host.dart';

/// Blocks the navigator [child] while a foreground task waits for its popup
/// ([foregroundPopupDelay]): from then on the barrier of the popup blocks
/// it, so that a quick action never lets a click through nor flashes. The
/// focus stays where it is.
class ForegroundWait extends ConsumerWidget {
  const ForegroundWait({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting =
        ref.watch(foregroundLockedProvider) &&
        !ref.watch(foregroundPopupShownProvider);
    // The pointer only: excluding the focus would drop the focus of the page,
    // which the keyboard needs back when the action is over.
    return AbsorbPointer(absorbing: waiting, child: child);
  }
}
