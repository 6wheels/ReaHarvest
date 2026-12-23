import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import '../../l10n/app_localizations.dart';
import '../../state/reaper.dart';
import '../../state/reaper_actions.dart';
import '../../state/tasks.dart';
import '../kit/kit.dart';

/// Runs [change] of a project file, after a confirmation unless REAPER is
/// reported closed (SPEC §5.7); failures are reported in the notification zone.
/// Returns whether [change] was done: not on a failure or a cancel.
Future<bool> runProjectChange(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() change,
) async {
  final l10n = AppLocalizations.of(context);
  final tasks = ref.read(tasksProvider.notifier);
  if (await ref.read(reaperStatusProvider)() != ReaperStatus.notRunning) {
    if (!context.mounted) return false;
    final readStatus = ref.read(reaperStatusProvider);
    var stillOpen = false;
    var checking = false;
    final confirmed = await showGlassDialog<bool>(
      context,
      (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(l10n.reaperOpenTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.reaperOpenHint),
              if (stillOpen) Text(l10n.reaperStillOpen),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: checking
                  ? null
                  : () async {
                      setState(() => checking = true);
                      final status = await readStatus();
                      if (!context.mounted) return;
                      if (status == ReaperStatus.notRunning) {
                        Navigator.of(context).pop(true);
                        return;
                      }
                      setState(() {
                        checking = false;
                        stillOpen = true;
                      });
                    },
              child: Text(l10n.retry),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return false;
  }
  try {
    await change();
    return true;
  } on TaskCancelled {
    return false;
  } on Object catch (error) {
    tasks.notify(failureMessage(l10n, error), level: NoticeLevel.error);
    return false;
  }
}

/// Opens [version] of [title] in REAPER; problems are reported in the
/// notification zone.
Future<void> openVersionInReaper(
  BuildContext context,
  WidgetRef ref,
  Title title,
  Version version,
) async {
  final l10n = AppLocalizations.of(context);
  final tasks = ref.read(tasksProvider.notifier);
  try {
    if (!await ref.read(reaperActionsProvider).openVersion(title, version)) {
      tasks.notify(l10n.reaperNotFound, level: NoticeLevel.warning);
    }
  } on Object catch (error) {
    tasks.notify(failureMessage(l10n, error), level: NoticeLevel.error);
  }
}

/// Text shown when an action fails with [error].
String failureMessage(AppLocalizations l10n, Object error) => switch (error) {
  ProjectEncodingException() => l10n.projectEncodingFailed,
  SharedVersionFolderException() => l10n.sharedVersionFolder,
  TitleTargetExistsException() => l10n.titleTargetExists,
  _ => l10n.actionFailed('$error'),
};
