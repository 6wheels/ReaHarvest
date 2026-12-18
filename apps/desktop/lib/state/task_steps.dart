import 'package:reaharvest_domain/reaharvest_domain.dart' show TaskStep;

import '../l10n/app_localizations.dart';

/// Label of [step]: with its [index] (from 1) of [total] and its [subject]
/// (the title) for a fix, and for the steps of a preview.
String taskStepLabel(
  AppLocalizations l10n,
  TaskStep step, {
  int? index,
  int? total,
  String? subject,
}) => switch (step) {
  TaskStep.inventory => l10n.taskStepInventory,
  TaskStep.fix => l10n.taskStepFix(index!, total!, subject!),
  TaskStep.check => l10n.taskStepCheck,
  TaskStep.read => l10n.taskStepRead(index!, total!, subject!),
  TaskStep.plan => l10n.taskStepPlan(index!, total!, subject!),
};

/// Detail of [step] at [done] of [total]: files for the inventory and its
/// check, operations for a fix, projects for a preview.
String taskStepDetail(
  AppLocalizations l10n,
  TaskStep step,
  int done,
  int total,
) => switch (step) {
  TaskStep.inventory || TaskStep.check => l10n.taskDetailFiles(done, total),
  TaskStep.fix => l10n.taskDetailOperations(done, total),
  TaskStep.read || TaskStep.plan => l10n.taskDetailProjects(done, total),
};
