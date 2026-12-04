import 'package:material_ui/material_ui.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../common/layout_labels.dart';

/// Index of the free tree in the layout choices, after the templates; the
/// current custom layout of an existing library comes after it.
final freeTreeChoice = LayoutTemplate.values.length;

/// The layout choices of a library: the templates, the free tree (unless
/// [allowFreeTree] is false), and the [custom] layout of an existing
/// library. When [locked], only the selected [choice] is shown.
class LayoutChoices extends StatelessWidget {
  const LayoutChoices({
    super.key,
    required this.choice,
    required this.onChoose,
    this.locked = false,
    this.allowFreeTree = true,
    this.custom,
  });

  final int choice;
  final ValueChanged<int> onChoose;
  final bool locked;
  final bool allowFreeTree;
  final Layout? custom;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final t in LayoutTemplate.values)
          if (!locked || choice == t.index)
            _LayoutChoice(
              name: switch (t) {
                LayoutTemplate.classic => l10n.layoutClassic,
                LayoutTemplate.projectOriented => l10n.layoutProjectOriented,
                LayoutTemplate.film => l10n.layoutFilm,
              },
              detail: layoutLevelsLabel(l10n, t.create()),
              selected: choice == t.index,
              onTap: () => onChoose(t.index),
            ),
        if (allowFreeTree && (!locked || choice == freeTreeChoice))
          _LayoutChoice(
            name: l10n.layoutFreeTree,
            detail: l10n.layoutFreeTreeHint,
            selected: choice == freeTreeChoice,
            onTap: () => onChoose(freeTreeChoice),
          ),
        if (custom case final custom?)
          _LayoutChoice(
            name: l10n.layoutCurrent,
            detail: layoutLevelsLabel(l10n, custom),
            selected: choice > freeTreeChoice,
            onTap: () => onChoose(freeTreeChoice + 1),
          ),
      ],
    );
  }
}

/// The levels of [layout], separated by slashes.
String layoutLevelsLabel(AppLocalizations l10n, Layout layout) =>
    layout.levels.map((level) => layoutLevelLabel(l10n, level)).join(' / ');

class _LayoutChoice extends StatelessWidget {
  const _LayoutChoice({
    required this.name,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: Space.s),
      child: PressableSurface(
        selected: selected,
        color: c.raised,
        side: BorderSide(color: c.border),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.m,
            vertical: Space.md,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: text.bodyLarge),
                    Text(
                      detail,
                      style: text.bodySmall?.copyWith(color: c.muted),
                    ),
                  ],
                ),
              ),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: Motion.fast,
                child: const ChoiceLight(checked: true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
