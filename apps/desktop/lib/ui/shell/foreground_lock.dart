import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/infra/foreground.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import 'foreground_wait.dart';

/// Blocks [child], the part of the interface outside of the navigator (the
/// tasks zone and the interrupted fix prompt), while a foreground task
/// waits or runs: nothing in it can be clicked, and once the popup shows,
/// nothing can be focused and its glass pane covers it (SPEC §5.2).
class ForegroundLock extends ConsumerWidget {
  const ForegroundLock({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(foregroundPhaseProvider);
    final shown = phase == ForegroundPhase.popup;
    return Stack(
      children: [
        AbsorbPointer(
          absorbing: phase != ForegroundPhase.free,
          // Not while waiting: the element that has the focus keeps it.
          child: ExcludeFocus(excluding: shown, child: child),
        ),
        // The clip bounds the blur of the pane to this area: a backdrop filter
        // blurs everything painted before it, the popup included.
        Positioned.fill(
          child: ClipRect(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: shown ? 1.0 : 0.0),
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
        ForegroundBarrier((phase) => phase != ForegroundPhase.free),
      ],
    );
  }
}
