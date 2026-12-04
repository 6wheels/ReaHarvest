import 'package:material_ui/material_ui.dart' hide Title;

import '../../theme/app_theme.dart';

class CellText extends StatelessWidget {
  const CellText(this.text, {this.end = false, super.key});

  final String text;
  final bool end;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.sm),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: end ? TextAlign.end : TextAlign.start,
      style: context.readout,
    ),
  );
}
