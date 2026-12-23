import 'package:material_ui/material_ui.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../common/formats.dart';
import '../common/layout_labels.dart';

/// Width of the dialog.
const _width = 600.0;

/// Shows [report] of the action [title] (SPEC §5.2), what it worked on
/// ([subject], e.g. the library scanned) under its title: one section per
/// kind of outcome, problems first, all collapsed, each item with its path.
Future<void> showReport(
  BuildContext context,
  String title,
  Report report, {
  String? subject,
}) => showGlassDialog(
  context,
  (context) => _ReportDialog(title, report, subject),
);

String _expectedLevelText(AppLocalizations l10n, LayoutLevel level) =>
    '\n${l10n.reportExpectedLevel(layoutLevelLabel(l10n, level))}';

String reportKindLabel(AppLocalizations l10n, ReportKind kind) =>
    switch (kind.level) {
      ReportLevel.error || ReportLevel.warning => _problemLabel(l10n, kind),
      ReportLevel.skipped || ReportLevel.done => _outcomeLabel(l10n, kind),
    };

/// Label of [kind], an error or a warning.
String _problemLabel(AppLocalizations l10n, ReportKind kind) => switch (kind) {
  ReportKind.scanFailed => l10n.reportScanFailed,
  ReportKind.corrupted => l10n.corruptedTitle,
  ReportKind.fileLost => l10n.reportFileLost,
  ReportKind.fixFailed => l10n.reportFixFailed,
  ReportKind.undoFailed => l10n.reportUndoFailed,
  ReportKind.undoCopyUnusable => l10n.reportUndoCopyUnusable,
  ReportKind.titleTooHigh => l10n.reportTitleTooHigh,
  ReportKind.misplacedLevel => l10n.reportMisplacedLevel,
  ReportKind.unknownValue => l10n.reportUnknownValue,
  ReportKind.outsideLayout => l10n.reportOutsideLayout,
  ReportKind.projectTooShallow => l10n.reportProjectTooShallow,
  ReportKind.knownVersionElsewhere => l10n.reportKnownVersionElsewhere,
  ReportKind.projectInTitleFolder => l10n.reportProjectInTitleFolder,
  ReportKind.severalProjectsInVersion => l10n.reportSeveralProjectsInVersion,
  ReportKind.duplicateVersionId => l10n.reportDuplicateVersionId,
  ReportKind.projectCopy => l10n.reportProjectCopy,
  ReportKind.orphanNode => l10n.orphanNodesTitle,
  ReportKind.fileOutsideTitle => l10n.reportFileOutsideTitle,
  ReportKind.mediaOutsideVersion => l10n.reportMediaOutsideVersion,
  ReportKind.missingMedia => l10n.reportMissingMedia,
  ReportKind.externalMedia => l10n.reportExternalMedia,
  ReportKind.recordPathNotMedia => l10n.reportRecordPathNotMedia,
  ReportKind.renderFileForm => l10n.reportRenderFileForm,
  ReportKind.referencedByPlugin => l10n.reportReferencedByPlugin,
  ReportKind.otherFile => l10n.reportOtherFile,
  ReportKind.leftover => l10n.reportLeftover,
  ReportKind.referencedByProject => l10n.reportReferencedByProject,
  ReportKind.projectUnreadable => l10n.reportProjectUnreadable,
  // coverage:ignore-start
  // Cannot happen: every kind of these levels has its label (tested).
  _ => throw ArgumentError.value(kind),
  // coverage:ignore-end
};

/// Label of [kind], something skipped or done.
String _outcomeLabel(AppLocalizations l10n, ReportKind kind) => switch (kind) {
  ReportKind.libraryUnavailable => l10n.reportLibraryUnavailable,
  ReportKind.targetExists => l10n.reportTargetExists,
  ReportKind.folderKept => l10n.reportFolderKept,
  ReportKind.leftoversKept => l10n.reportLeftoversKept,
  ReportKind.folderMoved => l10n.reportFolderMoved,
  ReportKind.fileRenamed => l10n.reportFileRenamed,
  ReportKind.fileUnsorted => l10n.reportFileUnsorted,
  ReportKind.leftoverUnsorted => l10n.reportLeftoverUnsorted,
  ReportKind.folderRemoved => l10n.reportFolderRemoved,
  ReportKind.fileMovedToAssets => l10n.reportFileMovedToAssets,
  ReportKind.projectMoved => l10n.reportProjectMoved,
  ReportKind.backupMoved => l10n.reportBackupMoved,
  ReportKind.mediaMoved => l10n.reportMediaMoved,
  ReportKind.mediaCopied => l10n.reportMediaCopied,
  ReportKind.mediaNormalized => l10n.reportMediaNormalized,
  ReportKind.ownerFromFolder => l10n.reportOwnerFromFolder,
  ReportKind.statusFromFolder => l10n.reportStatusFromFolder,
  ReportKind.fixUndone => l10n.reportFixUndone,
  // coverage:ignore-start
  // Cannot happen: every kind of these levels has its label (tested).
  _ => throw ArgumentError.value(kind),
  // coverage:ignore-end
};

/// What to do about the lines of [kind], shown above them, or null.
String? _kindHint(AppLocalizations l10n, ReportKind kind) => switch (kind) {
  ReportKind.undoCopyUnusable => l10n.reportUndoCopyUnusableHint,
  ReportKind.referencedByPlugin => l10n.reportReferencedByPluginHint,
  ReportKind.projectCopy => l10n.reportProjectCopyHint,
  ReportKind.otherFile => l10n.reportOtherFileHint,
  ReportKind.leftover => l10n.reportLeftoverHint,
  _ => null,
};

/// The [detail] of a line of [kind] as shown: the size of a leftover (its
/// bytes in the report), else as it is.
String reportDetail(ReportKind kind, String detail) =>
    kind == ReportKind.leftover
    ? formatSize(int.tryParse(detail) ?? 0)
    : detail;

class _ReportDialog extends StatelessWidget {
  const _ReportDialog(this.title, this.report, this.subject);

  final String title;
  final Report report;
  final String? subject;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final muted = context.type.caption.copyWith(color: c.muted);
    return AlertDialog(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title),
          if (subject case final subject?)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: SelectableText(subject, style: muted),
            ),
        ],
      ),
      content: SizedBox(
        width: _width,
        child: report.isEmpty
            ? Text(l10n.reportEmpty, style: muted)
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...reportSections(context, Report(report.ungrouped)),
                    for (final group in report.groups)
                      ..._titleGroup(context, group),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}

/// Header of the group of [version] in a fix preview or report: its label,
/// owner and status, then the folder it ends in.
Widget versionHeader(
  BuildContext context,
  ReportVersionGroup version, {
  String? counts,
}) {
  final l10n = AppLocalizations.of(context);
  final muted = context.type.caption.copyWith(color: context.colors.muted);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text([version.label, ?version.owner, ?version.status].join(' · ')),
      Text(
        version.folder == null
            ? l10n.fixVersionUnchanged
            : l10n.fixVersionFolder(version.folder!),
        style: muted,
      ),
      if (counts != null) Text(counts, style: muted),
    ],
  );
}

/// The title group: its name, its own lines, then one collapsed group per
/// version.
List<Widget> _titleGroup(BuildContext context, ReportTitleGroup group) => [
  Padding(
    padding: const EdgeInsets.only(top: Space.s, bottom: Space.xs),
    child: SelectableText(group.title, style: context.type.item),
  ),
  ...reportSections(context, group.report),
  for (final version in group.versions)
    if (!version.report.isEmpty)
      DisclosureTile(
        // As in the preview: blinking red on an error, amber when something
        // is left as it is, green otherwise.
        leading: SizedBox(
          width: IconSize.l,
          child: Center(
            child: version.report.hasErrors
                ? Led(context.colors.ledRed, mode: LedMode.blink)
                : version.report.hasWarnings || _skipped(version.report)
                ? Led(context.colors.ledAmber)
                : Led(context.colors.ledGreen),
          ),
        ),
        title: versionHeader(
          context,
          version,
          counts: AppLocalizations.of(context).reportLineCount(
            version.report.items.values.fold(0, (n, l) => n + l.length),
          ),
        ),
        children: reportSections(context, version.report),
      ),
];

/// Whether [report] holds a line that was skipped.
bool _skipped(Report report) =>
    report.sections.any((s) => s.$1.level == ReportLevel.skipped);

/// One collapsed section per kind of [report], problems first.
List<Widget> reportSections(BuildContext context, Report report) {
  final l10n = AppLocalizations.of(context);
  final c = context.colors;
  final muted = context.type.caption.copyWith(color: c.muted);
  return [
    for (final (kind, items) in report.sections)
      DisclosureTile(
        // The level as a light: blinking for an error, dark
        // when skipped, steady otherwise; the sections are in
        // the order of the levels.
        leading: SizedBox(
          width: IconSize.l,
          child: Center(
            child: switch (kind.level) {
              ReportLevel.error => Led(c.ledRed, mode: LedMode.blink),
              ReportLevel.warning => Led(c.ledAmber),
              ReportLevel.skipped => Led(c.muted, lit: false),
              ReportLevel.done => Led(c.ledGreen),
            },
          ),
        ),
        title: Text('${reportKindLabel(l10n, kind)} · ${items.length}'),
        children: [
          if (_kindHint(l10n, kind) case final hint?)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Text(hint, style: muted),
            ),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: SelectableText.rich(
                TextSpan(
                  text: item.path,
                  style: context.type.caption,
                  children: [
                    if (item.detail case final detail?)
                      TextSpan(
                        text: '\n${reportDetail(kind, detail)}',
                        style: muted,
                      ),
                    if (item.level case final level?)
                      TextSpan(
                        text: _expectedLevelText(l10n, level),
                        style: muted,
                      ),
                    if (item.target case final target?)
                      TextSpan(
                        text: '\n${l10n.reportTarget(target)}',
                        style: muted,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
  ];
}
