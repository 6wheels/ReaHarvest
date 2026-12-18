import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import '../../l10n/app_localizations.dart';
import '../../state/migration_actions.dart';
import '../../state/task_steps.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../dialogs/report_dialog.dart';

/// Width of the preview dialog.
const _previewWidth = 640.0;

/// Previews the migration [fixes] of each library (dry run, SPEC §5.8 step
/// 4): the plan of each fix, its counts and operations. Whether the user
/// confirmed them.
///
/// The [title] of the dialog and the label of its [action] button default
/// to the count of items to fix.
Future<bool> confirmFixes(
  BuildContext context,
  Map<FixRoot, List<MigrationFix>> fixes, {
  String? title,
  String? action,
}) async =>
    await showGlassDialog<bool>(
      context,
      (_) => FixPreview(fixes, title: title, action: action),
    ) ??
    false;

/// The preview of [confirmFixes].
class FixPreview extends ConsumerStatefulWidget {
  const FixPreview(this.fixes, {super.key, this.title, this.action});

  final Map<FixRoot, List<MigrationFix>> fixes;

  /// Title of the dialog and label of its action button, when not the
  /// count of items.
  final String? title;
  final String? action;

  @override
  ConsumerState<FixPreview> createState() => _FixPreviewState();
}

class _FixPreviewState extends ConsumerState<FixPreview> {
  final _previews = <PlanPreview>[];

  /// Each fix with its plan, once computed.
  List<(MigrationFix, MediaPlan)>? _plans;
  Object? _error;

  /// Where the computation stands, and the count of fixes of the libraries
  /// before the one it is in.
  PreviewProgress? _progress;
  var _before = 0;

  int get _count => widget.fixes.values.fold(0, (n, f) => n + f.length);

  @override
  void initState() {
    super.initState();
    unawaited(_compute());
  }

  /// Computes the plans, library by library.
  Future<void> _compute() async {
    final actions = ref.read(migrationActionsProvider);
    final plans = <(MigrationFix, MediaPlan)>[];
    try {
      for (final MapEntry(key: (library, source), value: fixes)
          in widget.fixes.entries) {
        final before = plans.length;
        final preview = actions.preview(
          library,
          fixes,
          source: source,
          onProgress: (progress) {
            if (mounted) {
              setState(() {
                _progress = progress;
                _before = before;
              });
            }
          },
        );
        _previews.add(preview);
        final byPath = await preview.plans;
        for (final fix in fixes) {
          plans.add((fix, byPath[fix.path]!));
        }
      }
    } on PreviewCancelled {
      return;
    } on Object catch (error) {
      if (mounted) setState(() => _error = error);
      return;
    }
    if (mounted) setState(() => _plans = plans);
  }

  @override
  void dispose() {
    for (final preview in _previews) {
      unawaited(preview.cancel());
    }
    super.dispose();
  }

  /// The progress of the computation: its step for the fix it is at (of
  /// all the fixes) and the projects read; unknown before the first step
  /// and while planning.
  Widget _previewProgress(AppLocalizations l10n) {
    final progress = _progress;
    if (progress == null) {
      return StepProgress(null, step: l10n.fixPreviewLoading);
    }
    final (:step, :index, :subject, :done, :known, total: _) = progress;
    return StepProgress(
      done == null ? null : done / known!,
      step: taskStepLabel(
        l10n,
        step,
        index: _before + index,
        total: _count,
        subject: subject,
      ),
      detail: done == null ? null : taskStepDetail(l10n, step, done, known!),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final muted = context.type.caption.copyWith(color: context.colors.muted);
    final plans = _plans;
    return AlertDialog(
      title: Text(widget.title ?? l10n.taskFix(_count)),
      content: SizedBox(
        width: _previewWidth,
        child: switch ((plans, _error)) {
          (_, final error?) => Text(
            l10n.fixPreviewFailed('$error'),
            style: muted,
          ),
          (null, _) => _previewProgress(l10n),
          (final plans?, _) => SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.s),
                  child: Text(l10n.fixPreviewHeading, style: muted),
                ),
                for (final (fix, plan) in plans) _PlanTile(fix, plan),
              ],
            ),
          ),
        },
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: plans == null
              ? null
              : () => Navigator.of(context).pop(true),
          child: Text(widget.action ?? l10n.taskFix(_count)),
        ),
      ],
    );
  }
}

/// The [plan] of [fix]: its counts, then its operations and what it leaves
/// as it is, collapsed.
class _PlanTile extends StatelessWidget {
  const _PlanTile(this.fix, this.plan);

  final MigrationFix fix;
  final MediaPlan plan;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final muted = context.type.caption.copyWith(color: c.muted);
    final counts = countPlan(plan);
    final failed = plan.blocked.items.containsKey(ReportKind.fixFailed);
    final nothing = plan.operations.isEmpty && plan.blocked.isEmpty;
    final lines = [
      for (final op in plan.operations)
        switch (op) {
          MoveFile(:final from, :final to) => l10n.fixOpMove(from, to),
          CopyFile(:final from, :final to) => l10n.fixOpCopy(from, to),
          RewriteProject(:final path) => l10n.fixOpRewrite(path),
          CreateTitle(:final dir) ||
          CreateNode(:final dir) => l10n.fixOpNode(joinPath(dir, nodeFileName)),
          _ => null,
        },
      for (final (kind, items) in plan.blocked.sections)
        for (final item in items)
          l10n.fixOpBlocked(
            reportKindLabel(l10n, kind),
            [item.path, ?item.detail].join(' · '),
          ),
    ].nonNulls;
    return DisclosureTile(
      // Blinking red when it fails, amber when it leaves files as they are,
      // green otherwise.
      leading: SizedBox(
        width: IconSize.l,
        child: Center(
          child: failed
              ? Led(c.ledRed, mode: LedMode.blink)
              : counts.blocked > 0
              ? Led(c.ledAmber)
              : Led(c.ledGreen),
        ),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fix.path == fix.target
                ? fix.path
                : l10n.toSortMove(fix.path, fix.target),
          ),
          Text(
            nothing
                ? l10n.fixPreviewNothing
                : [
                    l10n.fixCountMoved(counts.moved),
                    l10n.fixCountCopied(counts.copied),
                    l10n.fixCountRewritten(counts.rewritten),
                    if (counts.blocked > 0)
                      l10n.fixCountBlocked(counts.blocked),
                  ].join(' · '),
            style: muted,
          ),
        ],
      ),
      children: [
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: SelectableText(line, style: context.type.caption),
          ),
      ],
    );
  }
}
