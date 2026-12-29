import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/infra/foreground.dart';
import '../../state/tasks.dart';
import '../kit/kit.dart';
import 'cancel_task_dialog.dart';
import 'progress_popup.dart';
import 'tasks_zone.dart';

/// Time before another try to show the popup, while the navigator is not
/// there yet.
const _retryDelay = Duration(milliseconds: 200);

/// Shows the foreground tasks ([BackgroundTask.isBlocking]) one after the
/// other, each in a popup over the glass pane that blocks the interface
/// until the task ends (SPEC §5.2), as soon as [foregroundPhaseProvider]
/// asks for it and no question is open. Takes no room.
class ForegroundTaskHost extends ConsumerStatefulWidget {
  const ForegroundTaskHost({super.key});

  @override
  ConsumerState<ForegroundTaskHost> createState() => _ForegroundTaskHostState();
}

class _ForegroundTaskHostState extends ConsumerState<ForegroundTaskHost> {
  /// The task shown and the route of its popup.
  int? _shown;
  Route<void>? _route;
  Timer? _retry;

  /// Follows the tasks and the phase: two tasks can follow each other
  /// without a change of phase.
  void _sync() {
    final active = ref.read(tasksProvider).where((t) => t.isBlocking);
    if (active.any((t) => t.id == _shown)) return;
    final ended = _route;
    _shown = _route = null;
    if (active.isNotEmpty &&
        ref.read(foregroundPhaseProvider) == ForegroundPhase.popup &&
        !ref.read(foregroundPhaseProvider.notifier).isAsking) {
      _show(active.first.id);
    }
    // After the next popup is there: the page under them never gets the
    // focus in between. Removed, not popped: the popup may not be the top
    // route when a report opens at the same time.
    if (ended != null && ended.isActive) {
      appNavigatorKey.currentState?.removeRoute(ended);
    }
  }

  /// Pushes the popup of the task [id].
  void _show(int id) {
    final navigator = appNavigatorKey.currentState;
    if (navigator == null) {
      // The navigator is not there yet: try again, the task stays locked.
      _retry?.cancel();
      _retry = Timer(_retryDelay, _sync);
      return;
    }
    _shown = id;
    final route = _route = glassDialogRoute<void>(
      navigator.context,
      (_) => _ProgressPopup(id),
      barrierDismissible: false,
    );
    navigator.push(route);
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tasksProvider, (_, _) => _sync());
    ref.listen(foregroundPhaseProvider, (_, _) => _sync());
    return const SizedBox.shrink();
  }
}

/// Popup of the task [id]: Cancel and Escape ask for a confirmation first.
class _ProgressPopup extends ConsumerStatefulWidget {
  const _ProgressPopup(this.id);

  final int id;

  @override
  ConsumerState<_ProgressPopup> createState() => _ProgressPopupState();
}

class _ProgressPopupState extends ConsumerState<_ProgressPopup> {
  /// The route of the confirmation while it is open.
  Route<bool>? _confirmation;

  Future<void> _cancel() async {
    final task = ref
        .read(tasksProvider)
        .where((t) => t.id == widget.id)
        .firstOrNull;
    if (_confirmation != null || task == null || !task.canCancel) return;
    final route = _confirmation = glassDialogRoute<bool>(
      context,
      (_) => const CancelTaskDialog(),
    );
    final stop = await Navigator.of(context).push(route);
    if (!mounted) return;
    _confirmation = null;
    if (stop ?? false) ref.read(tasksProvider.notifier).cancel(widget.id);
  }

  /// The task ended: its confirmation goes with its popup.
  void _closeConfirmation() {
    if (_confirmation case final route? when route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final task = ref
        .watch(tasksProvider)
        .where((t) => t.id == widget.id)
        .firstOrNull;
    // Ended: the host removes the popup.
    if (task == null) return const SizedBox.shrink();
    ref.listen(tasksProvider, (_, tasks) {
      if (tasks.where((t) => t.id == widget.id).every((t) => t.isFinished)) {
        _closeConfirmation();
      }
    });
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _cancel},
        child: Focus(
          // A question opened with the popup, over it, has the focus.
          autofocus: ModalRoute.isCurrentOf(context) ?? true,
          child: ProgressPopup(task, onCancel: _cancel),
        ),
      ),
    );
  }
}
