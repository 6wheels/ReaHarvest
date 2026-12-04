import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import '../../l10n/app_localizations.dart';
import '../../state/providers.dart';
import '../../state/tasks.dart';
import '../../state/version_actions.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../common/layout_labels.dart';
import '../common/project_actions.dart';

/// Width of the dialog.
const _width = 420.0;

/// Moves [title] within its library (UI: « Déplacer… », SPEC §5.2): asks its
/// new layout position, then moves its folder after the REAPER warning, as
/// a foreground task. Failures, a position already taken included, are
/// reported in the notification zone.
Future<void> moveTitleFromUi(
  BuildContext context,
  WidgetRef ref,
  Title title,
) async {
  final library = ref.read(indexedLibrariesProvider)[title.libraryId];
  if (library?.layout == null) return;
  final l10n = AppLocalizations.of(context);
  final tasks = ref.read(tasksProvider.notifier);
  final target = await showGlassDialog<String>(
    context,
    (_) => MoveTitleDialog(
      library: library!,
      titles: ref.read(titlesProvider),
      title: title,
    ),
  );
  if (target == null || !context.mounted) return;
  final done = await runProjectChange(
    context,
    ref,
    () => ref.read(versionActionsProvider).moveTo(title, target),
  );
  if (done) tasks.notify(l10n.titleMoved);
}

/// Asks the layout position [title] moves to: one field per level of
/// [library] above the title (its name is kept), filled with its current
/// position, with the values suggested by [levelSuggestions] from its
/// indexed [titles], or free input (a new value says that the level will be
/// created). Pops the path of the new position ([layoutTarget]), never the
/// current one.
class MoveTitleDialog extends StatefulWidget {
  const MoveTitleDialog({
    super.key,
    required this.library,
    required this.titles,
    required this.title,
    this.autofocus = true,
  });

  final Library library;
  final List<Title> titles;
  final Title title;

  /// Whether the first field takes the focus when shown.
  final bool autofocus;

  @override
  State<MoveTitleDialog> createState() => _MoveTitleDialogState();
}

class _MoveTitleDialogState extends State<MoveTitleDialog> {
  late final Layout _layout = widget.library.layout!;
  late final _values = [
    for (var i = 0; i < _layout.levels.length - 1; i++)
      TextEditingController(text: _current(i)),
  ];

  /// Folder of the title at level [i] above it; empty for the unassigned
  /// folder.
  String _current(int i) {
    final folder = widget.title.path.split('/').elementAtOrNull(i) ?? '';
    final unassigned = folder.toLowerCase() == Layout.unassigned.toLowerCase();
    return unassigned ? '' : folder;
  }

  @override
  void dispose() {
    for (final c in _values) {
      c.dispose();
    }
    super.dispose();
  }

  /// The new position; null while a value cannot name a folder or the
  /// position is the current one.
  String? get _target {
    // The name of the title stays: renaming is another action.
    final name = widget.title.path.split('/').last;
    final target = layoutTarget(_layout, [
      for (final c in _values) c.text,
      name,
    ]);
    // The position unchanged, in any case, is not a move.
    return target?.toLowerCase() == widget.title.path.toLowerCase()
        ? null
        : target;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final target = _target;
    return AlertDialog(
      title: Text(l10n.moveTitleTitle),
      content: SizedBox(
        width: _width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.moveTitleHint,
              style: context.type.caption.copyWith(color: context.colors.muted),
            ),
            const SizedBox(height: Space.m),
            for (final (i, level)
                in _layout.levels.take(_values.length).indexed)
              LevelField(
                label: layoutLevelLabel(l10n, level),
                controller: _values[i],
                autofocus: widget.autofocus && i == 0,
                options: () => levelSuggestions(widget.library, widget.titles, [
                  for (final c in _values.take(i)) c.text.trim(),
                ]),
                error: null,
                newValueHint: l10n.levelWillBeCreated,
                onChanged: () => setState(() {}),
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
          onPressed: target == null
              ? null
              : () => Navigator.of(context).pop(target),
          child: Text(l10n.moveTitleAction),
        ),
      ],
    );
  }
}
