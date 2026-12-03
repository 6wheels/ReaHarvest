import 'package:material_ui/material_ui.dart' hide Title;

import '../../theme/app_theme.dart';

/// ReaHarvest logo, the same PNG as the application icon
/// (`assets/brand/reaharvest-1024.png`), drawn [size] pixels square.
class ReaHarvestLogo extends StatelessWidget {
  const ReaHarvestLogo({super.key, this.size = IconSize.hero});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'ReaHarvest',
    image: true,
    child: Image.asset(
      'assets/brand/reaharvest-1024.png',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    ),
  );
}
