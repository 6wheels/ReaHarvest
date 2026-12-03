import 'package:material_ui/material_ui.dart' hide Title;

import '../../theme/app_theme.dart';
import 'led.dart';

/// Issues of a title in one line (SPEC §5.2, §5.8 step 3): an amber light,
/// the [labels] of their kinds in muted text, and the [openLabel] button
/// that opens them.
class IssueLine extends StatelessWidget {
  const IssueLine({
    super.key,
    required this.labels,
    required this.openLabel,
    required this.onOpen,
  });

  final List<String> labels;
  final String openLabel;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        Led(c.ledAmber),
        const SizedBox(width: Space.s),
        Expanded(
          child: Text(
            labels.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.type.caption.copyWith(color: c.muted),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            textStyle: context.type.small,
          ),
          onPressed: onOpen,
          child: Text(openLabel),
        ),
      ],
    );
  }
}
