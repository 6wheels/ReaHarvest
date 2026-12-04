import 'package:material_ui/material_ui.dart' hide Title;
import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../common/formats.dart';
import '../kit/kit.dart';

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
