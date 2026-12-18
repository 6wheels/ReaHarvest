@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/theme/app_theme.dart';
import 'package:reaharvest/ui/kit/kit.dart';

import 'golden_harness.dart';

/// The drop-down at rest and with the keyboard focus.
void main() {
  goldenTest(
    'dropdown',
    (context) => Column(
      spacing: Space.s,
      children: [
        Dropdown<String>(
          label: 'Owner',
          value: 'sam',
          options: const {'sam': 'Sam', 'alex': 'Alex'},
          onChanged: (_) {},
        ),
        Dropdown<String>(
          autofocus: true,
          label: 'Status',
          value: 'mixing',
          options: const {'mixing': 'Mixing', 'done': 'Done'},
          onChanged: (_) {},
        ),
      ],
    ),
  );
}
