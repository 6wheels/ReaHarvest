import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../state/infra/foreground.dart';
import '../kit/kit.dart';

/// Draws the dialog of [showActionDialog]: [busy] while its action runs,
/// [onConfirm] to start it with the value collected.
typedef ActionDialogBuilder<V> = Widget Function(
  BuildContext context, {
  required bool busy,
  required ValueChanged<V> onConfirm,
});

/// Opens the dialog of [builder], which starts the foreground [action] and
/// stays open, busy, until the action ends or its popup shows (SPEC §5.2).
/// Returns once the dialog is closed and the action ended: its result, or
/// null when the dialog was cancelled. Rethrows the failure of [action].
Future<R?> showActionDialog<V, R>(
  BuildContext context,
  ActionDialogBuilder<V> builder,
  Future<R> Function(V value) action,
) async {
  // Not through the route: a route removed gives no result.
  Future<R>? running;
  await showGlassDialog<void>(
    context,
    (_) => _ActionHost<V>(
      builder,
      (value) => running = Future.sync(() => action(value)),
    ),
  );
  return await running;
}

/// Asks to confirm [run], then runs it from the dialog ([showActionDialog]);
/// [danger] as in [ConfirmDialog]. Returns whether it was done: false when
/// cancelled in the dialog. Rethrows the failure of [run], the cancellation
/// of its task included.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String content,
  required String action,
  required Future<void> Function() run,
  bool danger = false,
}) async {
  final done = await showActionDialog<void, bool>(
    context,
    (context, {required busy, required onConfirm}) => ConfirmDialog(
      title: title,
      content: content,
      action: action,
      cancel: AppLocalizations.of(context).cancel,
      danger: danger,
      busy: busy,
      onConfirm: () => onConfirm(null),
      onCancel: () => Navigator.of(context).pop(),
    ),
    (_) async {
      await run();
      return true;
    },
  );
  return done ?? false;
}

/// Closes the route of [context], unless it is closed already. Removed when
/// something is open over it (the popup of a task, a question), which stays.
void closeOwnRoute(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final navigator = Navigator.of(context);
  route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
}

/// Holds the progress of the dialog of [showActionDialog], and closes it.
class _ActionHost<V> extends ConsumerStatefulWidget {
  const _ActionHost(this.builder, this.action);

  final ActionDialogBuilder<V> builder;
  final Future<void> Function(V value) action;

  @override
  ConsumerState<_ActionHost<V>> createState() => _ActionHostState<V>();
}

class _ActionHostState<V> extends ConsumerState<_ActionHost<V>> {
  var _busy = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(foregroundPhaseProvider, (_, phase) {
      if (_busy && phase == ForegroundPhase.popup) closeOwnRoute(context);
    });
  }

  Future<void> _confirm(V value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.action(value);
    } on Object {
      // Told by the caller: showActionDialog rethrows it.
    }
    if (mounted) closeOwnRoute(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: widget.builder(context, busy: _busy, onConfirm: _confirm),
  );
}
