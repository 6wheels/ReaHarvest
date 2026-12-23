import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/infra/reaper_gate.dart';
import '../../state/reaper.dart';
import '../../state/tasks.dart';
import '../kit/kit.dart';
import 'cancel_task_dialog.dart';
import 'progress_popup.dart';
import 'reaper_open_dialog.dart';
import 'foreground_lock.dart';
import 'tasks_zone.dart';

/// How long a foreground task runs before its popup shows: a quick action
/// never flashes it, while the interface is blocked from its start. Long
/// enough for the quick version actions (a copy, a rename), short enough
/// for the wait not to feel dead.
const foregroundPopupDelay = Duration(milliseconds: 200);

/// How long the first check of REAPER holds the popup back: the check often
/// takes longer than [foregroundPopupDelay], which starts again when it ends,
/// so that it never makes a quick action flash the popup.
const reaperCheckPopupDelay = Duration(seconds: 1);

/// Whether the popup of a foreground task is shown: the glass pane over the
/// tasks zone follows it ([ForegroundLock]).
final foregroundPopupShownProvider = NotifierProvider<_PopupShown, bool>(
  _PopupShown.new,
);

class _PopupShown extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool shown) => state = shown;
}

/// Shows the foreground tasks ([BackgroundTask.foreground]) one after the
/// other, each in a popup over the glass pane that blocks the interface
/// until the task ends (SPEC §5.2). The popup shows after
/// [foregroundPopupDelay], at once when REAPER must be closed ([ReaperGate]),
/// and never once its task has ended. Takes no room.
class ForegroundTaskHost extends ConsumerStatefulWidget {
  const ForegroundTaskHost({super.key});

  @override
  ConsumerState<ForegroundTaskHost> createState() => _ForegroundTaskHostState();
}

class _ForegroundTaskHostState extends ConsumerState<ForegroundTaskHost> {
  /// The task waited for or shown, the delay before its popup, and the
  /// route of its popup.
  int? _shown;
  Timer? _delay;
  Route<void>? _route;

  Iterable<BackgroundTask> _active(List<BackgroundTask> tasks) =>
      tasks.where((t) => t.foreground && !t.isFinished);

  void _sync(List<BackgroundTask> tasks) {
    final active = _active(tasks);
    if (_shown case final id? when !active.any((t) => t.id == id)) {
      _delay?.cancel();
      // Removed, not popped: the popup may not be the top route when a
      // report opens at the same time.
      if (_route case final route? when route.isActive) {
        appNavigatorKey.currentState?.removeRoute(route);
      }
      _shown = _route = null;
      ref.read(foregroundPopupShownProvider.notifier).set(false);
    }
    if (_shown != null || active.isEmpty) return;
    final id = _shown = active.first.id;
    _showAfter(id, foregroundPopupDelay);
    // Its check may have started first.
    _syncWait(null, ref.read(reaperGateProvider)[id]);
  }

  void _showAfter(int id, Duration delay) {
    _delay?.cancel();
    _delay = Timer(delay, () => _show(id));
  }

  /// Follows the wait for REAPER of the task whose popup is not shown yet:
  /// held back by the first check, shown at once with a question.
  void _syncWait(ReaperWait? before, ReaperWait? wait) {
    final id = _shown;
    if (id == null || _route != null) return;
    if (wait == null) {
      if (before != null) _showAfter(id, foregroundPopupDelay);
    } else if (wait.isAsked) {
      _delay?.cancel();
      _show(id);
    } else if (before == null) {
      _showAfter(id, reaperCheckPopupDelay);
    }
  }

  /// Pushes the popup of [id] if its task is still there.
  void _show(int id) {
    if (_shown != id) return;
    final navigator = appNavigatorKey.currentState;
    if (navigator == null) {
      // The navigator is not there yet: try again, the task stays locked.
      _showAfter(id, foregroundPopupDelay);
      return;
    }
    if (!_active(ref.read(tasksProvider)).any((t) => t.id == id)) return;
    final route = _route = glassDialogRoute<void>(
      navigator.context,
      (_) => _ProgressPopup(id),
      barrierDismissible: false,
    );
    navigator.push(route);
    ref.read(foregroundPopupShownProvider.notifier).set(true);
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(tasksProvider, (_, tasks) => _sync(tasks));
    ref.listen(
      reaperGateProvider,
      (before, waits) => _syncWait(before?[_shown], waits[_shown]),
    );
    return const SizedBox.shrink();
  }
}

/// Popup of the task [id]: its progress, where Cancel and Escape ask for a
/// confirmation first, or the question of its wait for REAPER, where they
/// answer it.
class _ProgressPopup extends ConsumerStatefulWidget {
  const _ProgressPopup(this.id);

  final int id;

  @override
  ConsumerState<_ProgressPopup> createState() => _ProgressPopupState();
}

class _ProgressPopupState extends ConsumerState<_ProgressPopup> {
  /// The route of the confirmation while it is open.
  Route<bool>? _confirmation;

  /// Keeps the keyboard in the popup while no button has the focus.
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _cancel() async {
    final wait = ref.read(reaperGateProvider)[widget.id];
    if (wait?.isAsked ?? false) {
      return ref.read(reaperGateProvider.notifier).cancel(widget.id);
    }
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

  /// Follows the wait for REAPER: a question outdates the confirmation, and
  /// once answered, or while it is checked again, its button goes away with
  /// the focus: the popup takes it back, to hear Escape.
  void _syncWait(ReaperWait? before, ReaperWait? wait) {
    final asked = wait?.isAsked ?? false;
    if (asked) _closeConfirmation();
    if ((before?.isAsked ?? false) && (!asked || wait!.checking)) {
      _focus.requestFocus();
    }
  }

  /// The task ended, or asks about REAPER: the confirmation is outdated.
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
    ref.listen<ReaperWait?>(
      reaperGateProvider.select((w) => w[widget.id]),
      _syncWait,
    );
    final wait = ref.watch(reaperGateProvider.select((w) => w[widget.id]));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _cancel},
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          child: wait != null && wait.isAsked
              ? ReaperOpenDialog(
                  unknown: wait.status == ReaperStatus.unknown,
                  checking: wait.checking,
                  retried: wait.retried,
                  onRetry: () =>
                      ref.read(reaperGateProvider.notifier).retry(widget.id),
                  onCancel: _cancel,
                  onConfirmClosed: () => ref
                      .read(reaperGateProvider.notifier)
                      .confirmClosed(widget.id),
                )
              : ProgressPopup(task, onCancel: _cancel),
        ),
      ),
    );
  }
}
