import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/tasks.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import 'foreground_task_host.dart';

/// Blocks [child], the part of the interface outside of the navigator (the
/// tasks zone and the interrupted fix prompt), while a foreground task
/// waits or runs: nothing in it can be clicked or focused, and the glass
/// pane of the popup covers it once the popup shows (SPEC §5.2).
class ForegroundLock extends ConsumerWidget {
  const ForegroundLock({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = ref.watch(foregroundLockedProvider);
    final shown = ref.watch(foregroundPopupShownProvider);
    return Stack(
      children: [
        AbsorbPointer(
          absorbing: locked,
          child: ExcludeFocus(excluding: locked, child: child),
        ),
        // The clip bounds the blur of the pane to this area: a backdrop filter
        // blurs everything painted before it, the popup included.
        Positioned.fill(
          child: ClipRect(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: locked && shown ? 1.0 : 0.0),
              duration: Motion.medium,
              curve: Motion.curve,
              builder: (context, amount, _) => amount == 0
                  ? const SizedBox.shrink()
                  : IgnorePointer(
                      child: GlassPane(AlwaysStoppedAnimation(amount)),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
