/// A step of a long operation, mapped by the application to its label:
/// [read] and [plan] are the steps of a preview of fixes, the others those
/// of a batch of fixes.
enum TaskStep { inventory, fix, check, read, plan }

/// Port through which a long operation (a batch of migration fixes, SPEC
/// §7.2) tells its steps, progress and log lines, and learns whether it was
/// cancelled.
abstract interface class TaskReporter {
  /// Starts [step]; for [TaskStep.fix], its [index] (from 1) of [total] and
  /// the [subject] it works on (the path of its title). Its progress is
  /// unknown until [progress] is called.
  void step(TaskStep step, {int? index, int? total, String? subject});

  /// Progress of the current step: [done] of [total] items counted (files
  /// of the inventory or of its check, operations of a fix).
  void progress(int done, int total);

  /// Whether the operation was asked to stop.
  bool get isCancelled;

  /// Completes when the operation is asked to stop (already complete if it
  /// was); never completes otherwise.
  Future<void> get whenCancelled;

  /// A line for the log of the application.
  void log(String message, {bool warning = false});
}
