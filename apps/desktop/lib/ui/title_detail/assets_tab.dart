import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../../state/version_actions.dart';
import '../../theme/app_theme.dart';

/// Assets tab of a title (SPEC §5.9): until the assets view exists (#52), a
/// button opens the `Assets/` folder of the copy shown in the file explorer,
/// or a short text says there is none.
class AssetsTab extends ConsumerWidget {
  const AssetsTab(this.title, {super.key});

  final Title title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final present = ref.watch(assetsPresentProvider(title.id));
    final root = ref.watch(
      settingsProvider.select(
        (s) => s.library(title.libraryId)?.rootOf(title.source),
      ),
    );
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.all(Space.xl),
      child: switch (present.value) {
        null => const SizedBox(),
        false => Text(
          l10n.noAssets,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: c.muted),
        ),
        true => OutlinedButton(
          onPressed: root == null
              ? null
              : () => ref.read(openFolderProvider)(
                  p.joinAll([root, ...title.path.split('/'), 'Assets']),
                ),
          child: Text(l10n.openAssetsFolder),
        ),
      },
    );
  }
}
