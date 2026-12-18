@Tags(['golden'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';

import 'golden_harness.dart';

/// The known values only: an unknown one sweeps and never settles (it is
/// in the golden of the showcase).
void main() {
  goldenTest(
    'step_progress',
    (context) => const Column(
      spacing: Space.m,
      children: [
        StepProgress(
          0.4,
          step: 'Fix 2 of 3: Artist/Album/Song',
          detail: '16 / 40 operations',
        ),
        StepProgress(
          0,
          step:
              'Reading the projects of fix 1 of 1: a very long path to '
              'a title that does not fit on one line',
          detail: '0 / 12 projects',
        ),
        StepProgress(0.75, step: 'Inventory of the files'),
        StepProgress(1),
      ],
    ),
  );
}
