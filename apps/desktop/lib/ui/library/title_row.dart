import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../state/navigation.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import 'overview.dart';
import 'title_actions.dart';

/// Clickable title row: a click shows the title overview; its actions show
/// on hover at the end of the row.
class TitleRow extends ConsumerStatefulWidget {
  const TitleRow({
    super.key,
    required this.title,
    required this.selected,
    required this.child,
  });

  final Title title;
  final bool selected;
  final Widget child;

  @override
  ConsumerState<TitleRow> createState() => _TitleRowState();
}

class _TitleRowState extends ConsumerState<TitleRow> {
  var _hovered = false;

  @override
  void didUpdateWidget(TitleRow old) {
    super.didUpdateWidget(old);
    if (widget.selected && !old.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) revealSelectedTitle(context);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: PressableSurface(
        selected: widget.selected,
        radius: Radii.xs,
        onTap: () =>
            ref.read(overviewProvider.notifier).toggle(widget.title.id),
        child: Row(
          children: [
            // Lit edge of the selected strip.
            AnimatedContainer(
              duration: Motion.fast,
              width: Sizes.bar,
              margin: const EdgeInsets.symmetric(vertical: Space.sm),
              color: widget.selected ? c.accent : Colors.transparent,
            ),
            Expanded(child: widget.child),
            TitleActions(widget.title, visible: _hovered || widget.selected),
            const SizedBox(width: Space.s),
          ],
        ),
      ),
    );
  }
}
