import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../reaper.dart';
import '../tasks.dart';

final _log = Logger('reaper.gate');

/// Where the wait of a task for REAPER to be closed stands.
@immutable
final class ReaperWait {
  const ReaperWait({this.status, this.checking = false, this.retried = false});

  /// Last answer of the check: running or unknown; null during the first
  /// check, when nothing is asked yet.
  final ReaperStatus? status;

  /// A check runs.
  final bool checking;

  /// The user retried, and REAPER is still not known to be closed.
  final bool retried;

  /// Whether the user has a question to answer.
  bool get isAsked => status != null;
}

/// The one check that REAPER is closed before a project is changed (SPEC
/// §5.7): called in the turn of the library, right before writing. Holds the
/// waits by task id; the popup of the task shows their question.
class ReaperGate extends Notifier<Map<int, ReaperWait>> {
  /// Completed with the answer of each wait: whether writing is allowed.
  final _answers = <int, Completer<bool>>{};

  /// Tasks whose user confirmed that REAPER is closed.
  final _confirmed = <int>{};

  @override
  Map<int, ReaperWait> build() => const {};

  /// Waits until REAPER is closed for [task]. True when writing is allowed;
  /// false when the user cancels the question, or a cancellable task.
  Future<bool> waitUntilClosed(TaskControl task) async {
    final id = task.id;
    final answer = _answers[id] = Completer<bool>();
    unawaited(task.whenCancelled.then((_) => _answer(id, allowed: false)));
    unawaited(_check(id));
    return answer.future;
  }

  /// Checks again for the task [id].
  Future<void> retry(int id) async {
    final wait = state[id];
    if (wait == null || wait.checking) return;
    await _check(id);
  }

  /// Answers "Cancel" for the task [id]: nothing is written.
  void cancel(int id) => _answer(id, allowed: false);

  /// The user confirms that REAPER is closed, for the task [id] only; does
  /// nothing unless its state is unknown.
  void confirmClosed(int id) {
    final wait = state[id];
    if (wait == null || wait.checking || wait.status != ReaperStatus.unknown) {
      return;
    }
    _log.info('REAPER confirmed closed by the user');
    _confirmed.add(id);
    _answer(id, allowed: true);
  }

  Future<void> _check(int id) async {
    final before = state[id];
    _set(
      id,
      ReaperWait(
        status: before?.status,
        checking: true,
        retried: before?.retried ?? false,
      ),
    );
    final status = await _status();
    // Answered, or the application closed, during the check.
    if (!ref.mounted || !_answers.containsKey(id)) return;
    if (status == ReaperStatus.notRunning ||
        (status == ReaperStatus.unknown && _confirmed.contains(id))) {
      return _answer(id, allowed: true);
    }
    _log.info('A change waits for REAPER to be closed: ${status.name}');
    _set(id, ReaperWait(status: status, retried: before != null));
  }

  Future<ReaperStatus> _status() async {
    try {
      return await ref.read(reaperStatusProvider)();
    } on Object catch (error) {
      // Whatever failed, the state is not known: the user is asked.
      _log.warning('REAPER could not be checked', error);
      return ReaperStatus.unknown;
    }
  }

  void _set(int id, ReaperWait wait) => state = {...state, id: wait};

  /// Ends the wait of the task [id], if it still waits.
  void _answer(int id, {required bool allowed}) {
    final answer = _answers.remove(id);
    if (answer == null || !ref.mounted) return;
    state = {...state}..remove(id);
    answer.complete(allowed);
  }
}

final reaperGateProvider = NotifierProvider<ReaperGate, Map<int, ReaperWait>>(
  ReaperGate.new,
);
