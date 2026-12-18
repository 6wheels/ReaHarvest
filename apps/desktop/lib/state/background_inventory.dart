import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart' show xxh3Hasher;
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import 'navigation.dart';
import 'providers.dart';
import 'task_steps.dart';
import 'tasks.dart';

final _log = Logger('library.migration');

/// The first inventory of the organization of a library, taken in the
/// background (SPEC §5.8 step 2): started when the organize wizard has
/// written the library, resumed at startup while the organization is not
/// finished. A batch of fixes, or the end of the organization, [stop]s it
/// and resumes it in the foreground: one writer of the inventory at a time.
class BackgroundInventories {
  BackgroundInventories(this.ref);

  final Ref ref;

  /// Hasher of the files in the isolate (a top-level function).
  @visibleForTesting
  Future<String> Function(String) Function(RepositoryStorage) hasherOf =
      xxh3Hasher;

  /// The inventories running, by library: how to stop each and its end.
  final _running = <LibraryId, ({Completer<void> stop, Future<void> done})>{};

  /// Takes the inventory of the root of [entry] (`libraryRoot`) as a
  /// background task, cancellable, outside the turn of the library: the
  /// interrupted one resumed, or a new one ([takeInventoryOn]). Does nothing
  /// while one runs for [entry].
  void start(LibraryEntry entry) {
    if (_running.containsKey(entry.id)) return;
    final stop = Completer<void>();
    final done = ref
        .read(tasksProvider.notifier)
        .run((l10n) => l10n.taskInventory(entry.displayName), (task) async {
          final complete = await takeInventoryOn(
            entry.libraryRoot,
            hasherOf: hasherOf,
            reporter: MigrationTaskReporter(
              task,
              entry.displayName,
              stop: stop,
            ),
          );
          if (!complete) throw const TaskCancelled();
        })
        .whenComplete(() => _running.remove(entry.id));
    _running[entry.id] = (stop: stop, done: done);
  }

  /// Stops the inventory running in the background for [id], if any, and
  /// waits for its end: it is left to resume. Its task ends cancelled.
  Future<void> stop(LibraryId id) async {
    final running = _running[id];
    if (running == null) return;
    _log.info('Background inventory stopped, to resume in the foreground');
    if (!running.stop.isCompleted) running.stop.complete();
    await running.done;
  }

  /// Starts the inventory of each library whose organization is not
  /// finished ([preparingLibrariesProvider]) and whose latest inventory is
  /// missing or incomplete, once the batch running on it, if any, has
  /// ended: what the application does when it starts.
  Future<void> resume() async {
    final preparing = ref.read(preparingLibrariesProvider);
    for (final entry in ref.read(settingsProvider).libraries) {
      if (!preparing.contains(entry.id)) continue;
      try {
        // In the turn of the library: a batch taking the inventory ends
        // first, so that it has one writer.
        await ref.read(libraryTurnsProvider).run(entry.id, () async {
          if (await _inventoryToTakeIsolated(entry.libraryRoot)) start(entry);
        });
      } on Object catch (error) {
        _log.warning('Inventory of ${entry.displayName} unreadable', error);
      }
    }
  }
}

/// [_inventoryToTake] in an isolate (a top-level function: the closure
/// holds no state of the caller).
Future<bool> _inventoryToTakeIsolated(String root) =>
    Isolate.run(() => _inventoryToTake(root));

/// Whether the latest inventory of the folder [root] is missing or
/// incomplete.
Future<bool> _inventoryToTake(String root) async =>
    !((await Migration.latest(MountedFolderStorage(root)))
            ?.inventory
            .isComplete ??
        false);

final backgroundInventoriesProvider = Provider<BackgroundInventories>(
  BackgroundInventories.new,
);

/// [TaskReporter] of a migration step over the [task] of the library
/// [name]: steps shown with their labels, progress with the detail of its
/// counts, log lines prefixed with the library. Cancelled with the task, or
/// when [stop] completes.
final class MigrationTaskReporter implements TaskReporter {
  MigrationTaskReporter(this.task, this.name, {this.stop});

  final TaskControl task;
  final String name;
  final Completer<void>? stop;

  /// The step being run: what its counts are.
  TaskStep _step = TaskStep.inventory;

  @override
  void step(TaskStep step, {int? index, int? total, String? subject}) {
    _step = step;
    task.step(
      (l10n) => taskStepLabel(
        l10n,
        step,
        index: index,
        total: total,
        subject: subject,
      ),
    );
  }

  @override
  void progress(int done, int total) {
    final step = _step;
    task.progress(
      done / total,
      detail: (l10n) => taskStepDetail(l10n, step, done, total),
    );
  }

  @override
  bool get isCancelled => task.isCancelled || (stop?.isCompleted ?? false);

  @override
  Future<void> get whenCancelled => switch (stop) {
    final stop? => Future.any([task.whenCancelled, stop.future]),
    null => task.whenCancelled,
  };

  @override
  void log(String message, {bool warning = false}) =>
      _log.log(warning ? Level.WARNING : Level.INFO, '$name: $message');
}
