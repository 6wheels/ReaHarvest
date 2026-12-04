import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../common/formats.dart';
import '../kit/kit.dart';

/// Width of the dialog.
const _width = 420.0;

/// Asks which versions of [title] to keep (UI: « Garder uniquement ces
/// versions… », SPEC §5.4): one checkbox per version folder, [selected]
/// checked, at least one stays checked. The versions checked, the others
/// being moved to the trash by the caller; null if cancelled.
Future<List<Version>?> askVersionsToKeep(
  BuildContext context,
  Title title,
  Version selected,
) => showGlassDialog<List<Version>>(
  context,
  (_) => KeepVersionsDialog(title, selected),
);

/// The dialog of [askVersionsToKeep].
class KeepVersionsDialog extends StatefulWidget {
  const KeepVersionsDialog(this.title, this.selected, {super.key});

  final Title title;
  final Version selected;

  @override
  State<KeepVersionsDialog> createState() => _KeepVersionsDialogState();
}

class _KeepVersionsDialogState extends State<KeepVersionsDialog> {
  /// One version by folder, the most recent first.
  late final List<Version> _versions = () {
    final byFolder = <String, Version>{};
    for (final v in recentVersions(widget.title)) {
      if (v.folder case final folder?) byFolder.putIfAbsent(folder, () => v);
    }
    return byFolder.values.toList();
  }();

  late final Set<String?> _kept = {widget.selected.folder};

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final others = _versions.length - _kept.length;
    return AlertDialog(
      title: Text(l10n.keepOnlyVersionTitle),
      content: SizedBox(
        width: _width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              others > 0 ? l10n.keepOnlyVersionHint(others) : l10n.keepOnlyPick,
              style: context.type.caption.copyWith(color: context.colors.muted),
            ),
            const SizedBox(height: Space.m),
            for (final v in _versions)
              CheckRow(
                value: _kept.contains(v.folder),
                label: versionName(v),
                // At least one version stays checked.
                onChanged: _kept.contains(v.folder) && _kept.length == 1
                    ? null
                    : (on) => setState(
                        () => on ? _kept.add(v.folder) : _kept.remove(v.folder),
                      ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: others > 0
              ? () => Navigator.of(context).pop([
                  for (final v in _versions)
                    if (_kept.contains(v.folder)) v,
                ])
              : null,
          child: Text(l10n.keepOnlyVersionAction),
        ),
      ],
    );
  }
}
