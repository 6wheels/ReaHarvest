import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../tasks.dart';
import 'reaper_gate.dart';

/// The turns of the changes of one title.
extension TitleTurn on Ref {
  /// Runs [change] of [title] as a foreground task labelled [label], in the
  /// turn of its library: the interface is blocked by its popup, the change
  /// waits for the scan or the other action of the library and never runs
  /// with another change of the same node file. Its caller tells the outcome:
  /// rethrows what [change] throws, and throws [TaskCancelled] when cancelled
  /// while it waits; once started, the change goes to its end.
  ///
  /// For what changes no existing project; the others use [projectTurn].
  Future<T> titleTurn<T>(
    Title title,
    String Function(AppLocalizations l10n) label,
    Future<T> Function() change,
  ) => _turn(title, label, (_) => change());

  /// [titleTurn] of a [change] that rewrites, moves, renames or trashes a
  /// project or its folder: it starts once REAPER is closed ([ReaperGate]),
  /// and throws [TaskCancelled] when the user gives up.
  Future<T> projectTurn<T>(
    Title title,
    String Function(AppLocalizations l10n) label,
    Future<T> Function() change,
  ) => _turn(title, label, (task) async {
    await reaperClosed(task);
    return change();
  });

  /// Waits until REAPER is closed for [task] ([ReaperGate]); throws
  /// [TaskCancelled] when the user gives up.
  Future<void> reaperClosed(TaskControl task) async {
    if (!await read(reaperGateProvider.notifier).waitUntilClosed(task)) {
      throw const TaskCancelled();
    }
  }

  Future<T> _turn<T>(
    Title title,
    String Function(AppLocalizations l10n) label,
    Future<T> Function(TaskControl task) body,
  ) async => await read(tasksProvider.notifier).run<T>(
    label,
    body,
    foreground: true,
    quiet: true,
    cancellable: false,
    library: title.libraryId,
  ) as T;
}
