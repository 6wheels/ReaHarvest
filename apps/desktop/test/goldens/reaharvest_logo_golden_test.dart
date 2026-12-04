@Tags(['golden'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';

import 'golden_harness.dart';

void main() {
  goldenTest(
    'reaharvest_logo',
    (context) => const Row(
      children: [
        ReaHarvestLogo(),
        SizedBox(width: Space.m),
        ReaHarvestLogo(size: IconSize.m),
      ],
    ),
    withImages: true,
  );
}
