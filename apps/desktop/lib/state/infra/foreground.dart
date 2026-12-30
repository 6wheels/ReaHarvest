import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../tasks.dart';

/// How long a foreground task runs before its popup shows (SPEC §5.2): a
/// quick action never flashes it, while the interface is blocked from its
/// start.
const foregroundPopupDelay = Duration(seconds: 1);

/// Where the foreground tasks stand (SPEC §5.2).
enum ForegroundPhase {
  /// No foreground task: the interface is usable.
  free,

  /// The interface is blocked, the popup not shown yet.
  waiting,

  /// The popup covers the interface, or the question open instead
  /// ([ForegroundPhaseNotifier.ask]).
  popup,
}

/// When the popup of a foreground task shows: [foregroundPopupDelay] after
/// the start of the task, or at once with [showNow]. Computed from the tasks
/// only.
class ForegroundPhaseNotifier extends Notifier<ForegroundPhase> {
  /// The delay before the popup, kept once it has passed: tasks following
  /// each other wait it once.
  Timer? _delay;
  var _passed = false;

  /// Forgets the delay in the next turn of the event loop, unless another
  /// task follows at once.
  Timer? _reset;

  /// Number of questions open ([ask]).
  var _questions = 0;

  /// Whether a question is open: no new popup opens over it.
  bool get isAsking => _questions > 0;

  @override
  ForegroundPhase build() {
    ref.onDispose(_forget);
    // From the list received: a derived provider may still hold its old
    // value here, and nothing would free the interface afterwards.
    ref.listen(tasksProvider, (_, tasks) => state = _phaseOf(tasks));
    return _phaseOf(ref.read(tasksProvider));
  }

  ForegroundPhase _phaseOf(List<BackgroundTask> tasks) {
    if (!tasks.any((t) => t.isBlocking)) {
      if (_delay != null) _reset ??= Timer(Duration.zero, _forget);
      return ForegroundPhase.free;
    }
    _reset?.cancel();
    _reset = null;
    _delay ??= Timer(foregroundPopupDelay, _pass);
    // The question already blocks the interface, and must stay usable.
    if (isAsking) _passed = true;
    return _passed ? ForegroundPhase.popup : ForegroundPhase.waiting;
  }

  void _pass() {
    _passed = true;
    if (state == ForegroundPhase.waiting) state = ForegroundPhase.popup;
  }

  void _forget() {
    _delay?.cancel();
    _reset?.cancel();
    _delay = _reset = null;
    _passed = false;
  }

  /// Opens [question], a dialog to answer whatever runs (quit, unexpected
  /// error), and returns its answer. The popup waited for shows at once,
  /// under it; the one of a task that follows shows once it is closed.
  Future<T> ask<T>(Future<T> Function() question) async {
    showNow();
    _questions++;
    try {
      return await question();
    } finally {
      _questions--;
      // The same phase, but its popup may now open.
      if (ref.mounted && !isAsking) ref.notifyListeners();
    }
  }

  /// Shows the popup without waiting any longer: a question must be answered
  /// over it. Does nothing when no popup is waited for.
  void showNow() {
    if (state == ForegroundPhase.waiting) _pass();
  }
}

final foregroundPhaseProvider =
    NotifierProvider<ForegroundPhaseNotifier, ForegroundPhase>(
      ForegroundPhaseNotifier.new,
    );
