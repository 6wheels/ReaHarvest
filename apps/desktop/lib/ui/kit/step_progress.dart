import 'package:material_ui/material_ui.dart' hide Title;

import '../../theme/app_theme.dart';
import 'meter.dart';

/// Progress of a long action: a level [Meter] with its percentage readout
/// (`---` while unknown) and, above it when given, the [step] in progress
/// and its [detail] (its counts, e.g. `12 / 40 files`) on one line.
class StepProgress extends StatelessWidget {
  const StepProgress(this.value, {super.key, this.step, this.detail});

  /// From 0 to 1; null when unknown.
  final double? value;

  /// The step in progress, cut to one line.
  final String? step;

  /// The counts of the step, as a readout on the right.
  final String? detail;

  /// Width of the percentage readout.
  static const readoutWidth = 36.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final value = this.value;
    final step = this.step;
    final detail = this.detail;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (step != null || detail != null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  step ?? '',
                  style: context.type.caption.copyWith(color: c.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (detail != null) ...[
                const SizedBox(width: Space.s),
                Text(detail, style: context.readout.copyWith(color: c.muted)),
              ],
            ],
          ),
          const SizedBox(height: Space.s),
        ],
        Row(
          children: [
            Expanded(child: Meter(value)),
            const SizedBox(width: Space.s),
            SizedBox(
              width: readoutWidth,
              child: Text(
                value == null ? '---' : '${(value * 100).round()}%'.padLeft(4),
                textAlign: TextAlign.end,
                style: context.readout.copyWith(color: c.text),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
