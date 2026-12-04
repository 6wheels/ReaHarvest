import 'package:material_ui/material_ui.dart' hide Title;
import 'package:reaharvest_domain/reaharvest_domain.dart';

import '../../theme/app_theme.dart';
import '../shell/aurora.dart';
import '../kit/kit.dart';
import '../common/labels.dart';

class NameCell extends StatelessWidget {
  const NameCell(this.title, {this.tags = const [], super.key});

  final Title title;

  /// Tags shown after the name.
  final List<String> tags;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const SizedBox(width: Space.sm),
      _Swatch(title.id),
      const SizedBox(width: Space.s),
      Flexible(
        flex: 3,
        child: Text(
          titleName(title),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontWeight: Weights.medium),
        ),
      ),
      if (tags.isNotEmpty) ...[
        const SizedBox(width: Space.s),
        Flexible(flex: 2, child: TagLine(tags)),
      ] else
        const Spacer(),
    ],
  );
}

/// Side of the square of the colors of a title.
const _swatch = 18.0;

/// Small aurora swatch identifying a title in lists.
class _Swatch extends StatelessWidget {
  const _Swatch(this.id);

  final NodeId id;

  @override
  Widget build(BuildContext context) {
    final lights = AuroraPalette.of(
      id,
      light: Theme.of(context).brightness == Brightness.light,
    ).lights;
    return Container(
      width: _swatch,
      height: _swatch,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.xs),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [lights.first, lights.last],
        ),
      ),
    );
  }
}
