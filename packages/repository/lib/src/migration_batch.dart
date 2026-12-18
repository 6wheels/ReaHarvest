import 'dart:async';
import 'dart:isolate';

import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'fixes.dart';
import 'migration.dart';
import 'mounted_folder_storage.dart';
import 'progress_throttle.dart';
import 'undo.dart';

/// Outcome of a batch of migration fixes: its [report] (library paths), the
/// targets of the fixes applied (files attached to a title aside), to add to
/// the known values, and whether it was cancelled.
typedef BatchResult = ({
  Report report,
  List<String> knownPaths,
  bool cancelled,
});

/// Thrown by the batch when its reporter tells it was cancelled.
final class _Cancelled implements Exception {
  const _Cancelled();
}

/// Runs [fixes] on [storage] so that no file is lost (SPEC §5.8 step 5),
/// telling each step to [reporter]: first a new inventory (or the
/// interrupted one resumed), reusing the hashes of the previous one; then
/// the fixes one by one, one log line each; then the inventory check, whose
/// gaps are reported as errors. With no fix, no inventory is taken.
/// Cancellable between
/// two files and between two fixes: the result then tells what was done,
/// with `cancelled: true`. [usage] tells the projects referencing each
/// media ([mediaUsage]). Runs in the calling isolate.
///
/// A fix that fails is undone at once ([undoFix], SPEC §5.8 step 5) and
/// reported under [ReportKind.fixFailed] and [ReportKind.fixUndone]; the
/// batch goes on, and the fix gives no known value. If its undo fails too,
/// it is reported under [ReportKind.undoFailed] and the batch stops there,
/// without check: the fix stays to undo. Throws [FixToUndo] before any
/// change while a fix of the library is left to undo.
Future<BatchResult> runMigrationBatch(
  RepositoryStorage storage,
  List<MigrationFix> fixes, {
  required Map<String, List<String>> usage,
  required Future<String> Function(String path) hash,
  required TaskReporter reporter,
  DateTime? now,
}) async {
  final applied = <MigrationFix>[];
  var report = const Report();
  BatchResult result({required bool cancelled}) => (
    report: report,
    // A file attached to a title, or the media of a version, move no
    // folder.
    knownPaths: [
      for (final f in applied)
        if (f is! AttachFile && f is! OrganizeVersionMedia) f.target,
    ],
    cancelled: cancelled,
  );
  void checkCancelled() {
    if (reporter.isCancelled) throw const _Cancelled();
  }

  if (fixes.isEmpty) return result(cancelled: false);
  try {
    var migration = await _nextInventory(storage, now);
    reporter.step(TaskStep.inventory);
    await migration.inventory.take(
      hash,
      checkCancelled: checkCancelled,
      onProgress: reporter.progress,
    );
    for (final (i, fix) in fixes.indexed) {
      checkCancelled();
      reporter.step(
        TaskStep.fix,
        index: i + 1,
        total: fixes.length,
        subject: fix.target,
      );
      final previousFix = migration.journal.lastFix;
      Report done;
      var threw = false;
      try {
        done = await applyFixes(
          migration,
          [fix],
          usage: usage,
          onProgress: reporter.progress,
        );
      } on Object catch (error) {
        // A line of its journal could not be written.
        threw = true;
        done = Report({
          ReportKind.fixFailed: [ReportItem(fix.path, '$error')],
        });
      }
      if (!threw && migration.journal.unfinishedFix == null) {
        applied.add(fix);
      } else {
        try {
          // Read again: a line whose append threw may be on disk (#92),
          // its end line included. This fix is undone if its start line
          // is there, whether it ended or not.
          migration = await migration.reread();
          final failed = migration.journal.lastFix;
          if (failed != null && failed != previousFix) {
            done += await undoFix(storage, migration, failed);
            migration = await migration.reread();
          }
        } on Object catch (error) {
          done += Report({
            ReportKind.undoFailed: [ReportItem(fix.path, '$error')],
          });
          reporter.log('$fix\n$done', warning: true);
          report += done;
          return result(cancelled: false);
        }
      }
      reporter.log('$fix\n$done', warning: done.hasErrors);
      report += done;
    }
    checkCancelled();
    reporter.step(TaskStep.check);
    final check = await migration.inventory.check(
      hash,
      locate: migration.journal.locate,
      checkCancelled: checkCancelled,
      onProgress: reporter.progress,
    );
    reporter.log(
      'inventory checked${check.isEmpty ? ', no file lost' : '\n$check'}',
      warning: check.hasErrors,
    );
    report += check;
  } on _Cancelled {
    reporter.log(
      'cancelled after ${applied.length} of ${fixes.length} fixes',
      warning: true,
    );
    return result(cancelled: true);
  }
  return result(cancelled: false);
}

/// The migration whose inventory comes next on [storage]: a fresh one for
/// each batch, seeded by the latest one, unless the latest one was
/// interrupted (resumed): files changed or added since the previous one are
/// covered. Throws [FixToUndo] while a fix of the library is left to undo.
Future<Migration> _nextInventory(
  RepositoryStorage storage,
  DateTime? now,
) async {
  final previous = await Migration.latest(storage);
  if (previous?.journal.unfinishedFix case final fix?) {
    throw FixToUndo(previous!.journal.pathOf(fix) ?? '');
  }
  return previous != null && !previous.inventory.isComplete
      ? previous
      : Migration.start(storage, now: now, previous: previous);
}

/// Takes an inventory of [storage] alone, with no fix (SPEC §5.8 step 2:
/// the first inventory of an organization, in the background): the
/// interrupted one resumed, or a new one seeded by the latest one, as a
/// batch does. Returns whether it is complete: cancelled ([reporter])
/// between two files, it is resumed by the next inventory. Throws
/// [FixToUndo] while a fix of the library is left to undo.
Future<bool> takeInventory(
  RepositoryStorage storage, {
  required Future<String> Function(String path) hash,
  required TaskReporter reporter,
  DateTime? now,
}) async {
  final migration = await _nextInventory(storage, now);
  try {
    await migration.inventory.take(
      hash,
      checkCancelled: () {
        if (reporter.isCancelled) throw const _Cancelled();
      },
      onProgress: reporter.progress,
    );
  } on _Cancelled {
    reporter.log('inventory cancelled, to resume', warning: true);
    return false;
  }
  reporter.log('inventory taken');
  return true;
}

/// Runs [takeInventory] on the library folder [root], in one isolate, as
/// [runMigrationBatchOn] does.
Future<bool> takeInventoryOn(
  String root, {
  required Future<String> Function(String) Function(RepositoryStorage) hasherOf,
  required TaskReporter reporter,
}) => _runOn(root, reporter, _inventoryJob(hasherOf));

/// The job of [takeInventoryOn] (a separate function: the closure must
/// capture nothing else).
_Job<bool> _inventoryJob(
  Future<String> Function(String) Function(RepositoryStorage) hasherOf,
) =>
    (storage, reporter) =>
        takeInventory(storage, hash: hasherOf(storage), reporter: reporter);

/// Runs [runMigrationBatch] on the library folder [root], in one isolate,
/// hashing with `hasherOf(storage)` ([hasherOf] must be a top-level
/// function). The steps, progress and log lines of the isolate are given to
/// [reporter]; its cancellation is sent to the isolate as a message.
/// Rethrows an error of the batch.
Future<BatchResult> runMigrationBatchOn(
  String root,
  List<MigrationFix> fixes, {
  required Map<String, List<String>> usage,
  required Future<String> Function(String) Function(RepositoryStorage) hasherOf,
  required TaskReporter reporter,
}) => _runOn(root, reporter, _batchJob(fixes, usage, hasherOf));

/// The job of [runMigrationBatchOn] (a separate function: the closure must
/// capture nothing else).
_Job<BatchResult> _batchJob(
  List<MigrationFix> fixes,
  Map<String, List<String>> usage,
  Future<String> Function(String) Function(RepositoryStorage) hasherOf,
) =>
    (storage, reporter) => runMigrationBatch(
      storage,
      fixes,
      usage: usage,
      hash: hasherOf(storage),
      reporter: reporter,
    );

/// A job run in an isolate on the storage of a library folder.
typedef _Job<T> = Future<T> Function(
  RepositoryStorage storage,
  TaskReporter reporter,
);

/// The result of a job, sent last by its isolate.
final class _Done<T> {
  const _Done(this.value);

  final T value;
}

/// Runs [job] on the library folder [root] in one isolate. The steps,
/// progress and log lines of the isolate are given to [reporter]; its
/// cancellation is sent to the isolate as a message. Rethrows an error of
/// the job.
Future<T> _runOn<T>(String root, TaskReporter reporter, _Job<T> job) async {
  final events = ReceivePort();
  final done = Completer<T>();
  SendPort? control;
  var cancelled = false;
  // Pushed to the isolate as soon as the reporter is cancelled; before the
  // isolate gives its port, sent when the port arrives.
  unawaited(
    reporter.whenCancelled.then((_) {
      cancelled = true;
      control?.send(null);
    }),
  );
  events.listen((message) {
    switch (message) {
      case final SendPort port:
        control = port;
        if (cancelled) port.send(null);
      case (
        final TaskStep step,
        final int? index,
        final int? total,
        final String? subject,
      ):
        reporter.step(step, index: index, total: total, subject: subject);
      case (final int done, final int total):
        reporter.progress(done, total);
      case (final String text, final bool warning):
        reporter.log(text, warning: warning);
      case _Done(:final value):
        done.complete(value as T);
    }
  });
  try {
    await _spawn(root, job, events.sendPort);
    // Sent last on the same port: every event before it was given.
    return await done.future;
  } finally {
    events.close();
  }
}

/// Runs [job] in a new isolate (a separate function: the closure must
/// capture nothing else).
Future<void> _spawn<T>(String root, _Job<T> job, SendPort events) =>
    Isolate.run(() async {
      final control = ReceivePort();
      final reporter = _PortReporter(events);
      control.listen((_) => reporter.cancel());
      events.send(control.sendPort);
      try {
        events.send(_Done(await job(MountedFolderStorage(root), reporter)));
      } finally {
        control.close();
      }
    });

/// [TaskReporter] of the isolate: sends the events to [_events], the
/// progress throttled ([ProgressThrottle]) so that the batch is not slowed
/// by its messages.
final class _PortReporter implements TaskReporter {
  _PortReporter(this._events);

  final SendPort _events;

  final _throttle = ProgressThrottle();

  final _cancelled = Completer<void>();

  /// Called when the cancellation message arrives.
  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }

  @override
  void step(TaskStep step, {int? index, int? total, String? subject}) {
    _throttle.reset();
    _events.send((step, index, total, subject));
  }

  @override
  void progress(int done, int total) {
    if (_throttle.pass(done, total)) _events.send((done, total));
  }

  @override
  bool get isCancelled => _cancelled.isCompleted;

  @override
  Future<void> get whenCancelled => _cancelled.future;

  @override
  void log(String message, {bool warning = false}) =>
      _events.send((message, warning));
}
