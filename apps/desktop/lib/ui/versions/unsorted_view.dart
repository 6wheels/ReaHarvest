import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../state/navigation.dart';
import '../../state/tasks.dart';
import '../../state/version_actions.dart';
import '../../theme/app_theme.dart';
import '../formats.dart';
import '../kit/kit.dart';
import 'version_ui_actions.dart';

/// Unsorted files of a title (SPEC §5.8, #180): each one is moved to the
/// trash of the title (default action) or deleted permanently, after a
/// confirmation. Read only for the members who may not handle them.
class UnsortedView extends ConsumerWidget {
  const UnsortedView(this.title, {super.key});

  final Title title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final files = ref.watch(unsortedProvider(title.id)).value ?? const [];
    final editable = ref.watch(canHandleUnsortedProvider(title.libraryId));
    return UnsortedList(
      files,
      editable: editable,
      onTrash: (f) => _run(context, ref, f, trash: true),
      onDelete: (f) => _run(context, ref, f, trash: false),
    );
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    StorageEntry file, {
    required bool trash,
  }) async {
    final l10n = AppLocalizations.of(context);
    final tasks = ref.read(tasksProvider.notifier);
    final actions = ref.read(versionActionsProvider);
    final name = p.posix.basename(file.path);
    final confirmed = await confirm(
      context,
      title: trash
          ? l10n.unsortedTrashTitle(name)
          : l10n.unsortedDeleteTitle(name),
      content: trash ? l10n.unsortedTrashHint : l10n.unsortedDeleteHint,
      action: trash ? l10n.unsortedTrash : l10n.unsortedDelete,
      danger: !trash,
    );
    if (confirmed != true || !context.mounted) return;
    try {
      if (trash) {
        await actions.trashUnsortedFile(title, file.path);
        tasks.notify(l10n.unsortedTrashed);
      } else {
        await actions.deleteUnsortedFile(title, file.path);
        tasks.notify(l10n.unsortedDeleted);
      }
    } on Object catch (e) {
      fail(tasks, l10n, e);
    }
  }
}

/// The unsorted [files] with their actions; read only unless [editable].
/// Without any state, to be shown in the showcase.
class UnsortedList extends StatelessWidget {
  const UnsortedList(
    this.files, {
    required this.editable,
    this.onTrash,
    this.onDelete,
    super.key,
  });

  final List<StorageEntry> files;
  final bool editable;
  final ValueChanged<StorageEntry>? onTrash;
  final ValueChanged<StorageEntry>? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(Space.xl),
      children: [
        SectionLabel(l10n.unsorted),
        const SizedBox(height: Space.s),
        Text(
          editable ? l10n.unsortedHint : l10n.unsortedReadOnly,
          style: text.bodySmall?.copyWith(color: c.muted),
        ),
        const SizedBox(height: Space.s),
        for (final f in files)
          Row(
            children: [
              const Icon(Icons.insert_drive_file_outlined, size: IconSize.m),
              const SizedBox(width: Space.s),
              Expanded(
                child: Text(
                  p.posix.basename(f.path),
                  overflow: TextOverflow.ellipsis,
                  style: text.bodyMedium,
                ),
              ),
              Text(
                formatSize(f.size),
                style: text.bodySmall?.copyWith(color: c.muted),
              ),
              if (editable) ...[
                const SizedBox(width: Space.s),
                Tooltip(
                  message: l10n.unsortedFileAsAssetHint,
                  child: OutlinedButton(
                    onPressed: null,
                    child: Text(l10n.unsortedFileAsAsset),
                  ),
                ),
                const SizedBox(width: Space.s),
                OutlinedButton(
                  onPressed: () => onTrash?.call(f),
                  child: Text(l10n.unsortedTrash),
                ),
                IconButton(
                  tooltip: l10n.unsortedDelete,
                  onPressed: () => onDelete?.call(f),
                  icon: const Icon(
                    Icons.delete_forever_outlined,
                    size: IconSize.l,
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }
}
