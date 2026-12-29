import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/infra/foreground.dart';

/// Blocks the navigator [child], mouse and keyboard, from the start of a
/// foreground task to the first frame of its popup (SPEC §5.2): from then on
/// the popup blocks it. The focus stays where it is.
class ForegroundWait extends ConsumerStatefulWidget {
  const ForegroundWait({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<ForegroundWait> createState() => _ForegroundWaitState();
}

class _ForegroundWaitState extends ConsumerState<ForegroundWait> {
  /// Keys held when the wait or the popup started, or pressed before the
  /// popup is there: their repeats do nothing until they are pressed again.
  final _held = <PhysicalKeyboardKey>{};

  /// Whether a frame was drawn since the popup was asked for, again once a
  /// question is closed: only then can it be clicked, and have the focus.
  var _popupDrawn = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_onKey);
    ref.listenManual(foregroundPhaseProvider, (_, phase) {
      _popupDrawn = false;
      if (phase == ForegroundPhase.free) return;
      _held.addAll(HardwareKeyboard.instance.physicalKeysPressed);
      if (phase == ForegroundPhase.popup) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _popupDrawn = true);
      }
    }, fireImmediately: true);
  }

  bool _blocks(ForegroundPhase phase) => switch (phase) {
    ForegroundPhase.free => false,
    ForegroundPhase.waiting => true,
    ForegroundPhase.popup => !_popupDrawn,
  };

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_onKey);
    super.dispose();
  }

  KeyEventResult _onKey(KeyEvent event) {
    final blocked = _blocks(ref.read(foregroundPhaseProvider));
    final key = event.physicalKey;
    if (event is KeyDownEvent && blocked) {
      _held.add(key);
    } else if (event is! KeyRepeatEvent) {
      _held.remove(key);
    }
    return blocked || _held.contains(key)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final waiting = ref.watch(
      foregroundPhaseProvider.select((p) => p == ForegroundPhase.waiting),
    );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        // The barrier blocks the pointer; this one blocks the semantics.
        AbsorbPointer(absorbing: waiting, child: widget.child),
        ForegroundBarrier(_blocks),
      ],
    );
  }
}

/// Catches the pointer over its [Stack], as its last child, while [blocks].
/// It reads the phase at each hit test, so that it blocks before the next
/// frame. For the text fields it is one of them: a click on it neither takes
/// their focus away nor closes them.
class ForegroundBarrier extends ConsumerWidget {
  const ForegroundBarrier(this.blocks, {super.key});

  final bool Function(ForegroundPhase phase) blocks;

  bool _blocks(WidgetRef ref) => blocks(ref.read(foregroundPhaseProvider));

  @override
  Widget build(BuildContext context, WidgetRef ref) => Positioned.fill(
    child: TextFieldTapRegion(
      child: CustomPaint(painter: _BarrierPainter(() => _blocks(ref))),
    ),
  );
}

/// Paints nothing; hit while [blocks].
class _BarrierPainter extends CustomPainter {
  const _BarrierPainter(this.blocks);

  final bool Function() blocks;

  @override
  void paint(Canvas canvas, Size size) {}

  @override
  bool hitTest(Offset position) => blocks();

  @override
  bool shouldRepaint(_BarrierPainter old) => false;
}
