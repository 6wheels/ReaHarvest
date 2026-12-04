import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import '../../l10n/app_localizations.dart';
import '../../state/migration_actions.dart';
import '../../state/navigation.dart';
import '../../state/version_actions.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../common/project_actions.dart';
import '../dialogs/report_dialog.dart';
import '../to_sort/fix_dialog.dart';
import '../versions/version_ui_actions.dart' show confirm;

/// Kinds of issue that "Organize the media of this version…" fixes.
const _mediaKinds = {
  ReportKind.mediaOutsideVersion,
  ReportKind.recordPathNotMedia,
};

/// Issues of the selected [version] of [title] (SPEC §5.8 step 3): one line
/// per issue, with a button for the fixes made from here (#84): the media
/// of the version, and its render target. Nothing when it has none. The
/// buttons are for an adopted version of a title that is not read only; the
/// render one for a version in its own version folder.
class VersionIssues extends ConsumerWidget {
  const VersionIssues(this.title, this.version, {super.key});

  final Title title;
  final Version version;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final issues = ref.watch(
      versionIssuesProvider((
        title.libraryId,
        title.source,
        joinPath(title.path, version.fileName),
      )),
    );
    if (issues.isEmpty) return const SizedBox.shrink();
    final kinds = {for (final i in issues) i.kind};
    final fixable = !title.isReadOnly && version.isAdopted;
    return Padding(
      padding: const EdgeInsets.only(top: Space.l),
      child: IssueList(
        l10n.versionIssues,
        [
          for (final i in issues)
            IssueEntry(
              reportKindLabel(l10n, i.kind),
              details: [
                for (final line in (i.item.detail ?? '').split('\n'))
                  if (line.isNotEmpty) line,
              ],
              hint: switch (i.kind) {
                ReportKind.missingMedia => l10n.issueHintMissingMedia,
                ReportKind.externalMedia => l10n.issueHintExternalMedia,
                _ => null,
              },
            ),
        ],
        actions: [
          if (fixable &&
              version.folder != null &&
              kinds.any(_mediaKinds.contains))
            IssueAction(
              l10n.organizeVersionMedia,
              Icons.drive_file_move_outlined,
              () => _organizeMedia(context, ref),
            ),
          if (fixable &&
              version.folder != null &&
              !title.versions.any(
                (v) => v != version && v.folder == version.folder,
              ) &&
              kinds.contains(ReportKind.renderFileForm))
            IssueAction(
              l10n.renderIntoRenders,
              Icons.output_rounded,
              () => _renderIntoRenders(context, ref, issues),
            ),
        ],
      ),
    );
  }

  /// Asks to confirm the rewrite of the project, then sets its render
  /// target.
  Future<void> _renderIntoRenders(
    BuildContext context,
    WidgetRef ref,
    List<LibraryIssue> issues,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await confirm(
      context,
      title: l10n.renderIntoRenders,
      content: l10n.renderIntoRendersConfirm(
        version.fileName,
        issues
                .where((i) => i.kind == ReportKind.renderFileForm)
                .firstOrNull
                ?.item
                .detail ??
            '',
      ),
      action: l10n.renderIntoRenders,
    );
    if (confirmed != true || !context.mounted) return;
    await runProjectChange(
      context,
      ref,
      () => ref.read(versionActionsProvider).renderIntoRenders(title, version),
    );
  }

  /// Previews the fix of the media of the version, then runs it after the
  /// REAPER warning.
  Future<void> _organizeMedia(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context);
    final label = actionLabel(l10n.organizeVersionMedia);
    final confirmed = await confirmFixes(
      context,
      {
        (title.libraryId, title.source): [
          MigrationActions.versionMediaFix(title, version),
        ],
      },
      title: label,
      action: label,
    );
    if (!confirmed || !context.mounted) return;
    await runProjectChange(
      context,
      ref,
      () => ref
          .read(migrationActionsProvider)
          .organizeVersionMedia(title, version),
    );
  }
}
