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
    final groups = plan.blocked.groups;
    // Grouped by version when the plan is (SPEC §5.2): the lines of the title
    // first, then a collapsed group per version.
    final title = groups.firstOrNull;
    final lines = _lines(
      l10n,
      title == null
          ? plan.operations
          : plan.operations.where((op) => _versionOf(op) == null),
      title?.report ?? plan.blocked,
    );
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
            nothing ? l10n.fixPreviewNothing : _countsText(l10n, counts),
            style: muted,
          ),
        ],
      ),
      children: [
        for (final line in lines) _Line(line),
        for (final version in title?.versions ?? const <ReportVersionGroup>[])
          _VersionTile(version, [
            for (final op in plan.operations)
              if (_versionOf(op) == version.source) op,
          ]),
      ],
    );
  }
}

/// The version an operation belongs to; null for the title.
String? _versionOf(MediaOperation op) => switch (op) {
  MoveFile(:final version) ||
  CopyFile(:final version) ||
  CreateFolder(:final version) ||
  SetVersionEntries(:final version) ||
  RewriteProject(:final version) => version,
  _ => null,
};

/// The lines of [operations], then of what [blocked] leaves as it is.
List<String> _lines(
  AppLocalizations l10n,
  Iterable<MediaOperation> operations,
  Report blocked,
) => [
  for (final op in operations)
    switch (op) {
      MoveFile(:final from, :final to) => l10n.fixOpMove(from, to),
      CopyFile(:final from, :final to) => l10n.fixOpCopy(from, to),
      RewriteProject(:final path) => l10n.fixOpRewrite(path),
      RemoveFolder(:final path) => l10n.fixOpRemoveFolder(path),
      CreateTitle(:final dir) ||
      CreateNode(:final dir) => l10n.fixOpNode(joinPath(dir, nodeFileName)),
      _ => null,
    },
  for (final (kind, items) in blocked.sections)
    for (final item in items)
      l10n.fixOpBlocked(
        reportKindLabel(l10n, kind),
        [item.path, ?item.detail].join(' · '),
      ),
].nonNulls.toList();

class _Line extends StatelessWidget {
  const _Line(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.xs),
    child: SelectableText(text, style: context.type.caption),
  );
}

/// One version of a title: its header with its counts, then its operations
/// and what it leaves as it is, collapsed.
class _VersionTile extends StatelessWidget {
  const _VersionTile(this.version, this.operations);

  final ReportVersionGroup version;
  final List<MediaOperation> operations;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final counts = countPlan((operations: operations, blocked: version.report));
    final failed = version.report.items.containsKey(ReportKind.fixFailed);
    final nothing = operations.isEmpty && version.report.isEmpty;
    return DisclosureTile(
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
      title: versionHeader(
        context,
        version,
        counts: nothing ? l10n.fixPreviewNothing : _countsText(l10n, counts),
      ),
      children: [
        for (final line in _lines(l10n, operations, version.report))
          _Line(line),
      ],
    );
  }
}

/// The counts of a plan, on one line.
String _countsText(AppLocalizations l10n, MediaPlanCounts counts) => [
  l10n.fixCountMoved(counts.moved),
  l10n.fixCountCopied(counts.copied),
  l10n.fixCountRewritten(counts.rewritten),
  if (counts.blocked > 0) l10n.fixCountBlocked(counts.blocked),
].join(' · ');
