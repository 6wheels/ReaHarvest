@Tags(['golden'])
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reaharvest/ui/kit/kit.dart';

import 'golden_harness.dart';

/// Width of the specimens, the margins of the dialog included.
const _width = 520.0;

/// Each style waiting for an answer, then busy below. The light of the busy
/// button is still: a breathing one never settles. Wide enough for the buttons
/// to stay on one line, as in the application.
void main() {
  void specimens(
    String name, {
    required String title,
    required String content,
    required String action,
    bool danger = false,
  }) => goldenTest(
    name,
    width: _width,
    (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: Column(
        children: [
          for (final busy in [false, true])
            ConfirmDialog(
              title: title,
              content: content,
              action: action,
              cancel: 'Cancel',
              danger: danger,
              busy: busy,
              onConfirm: () {},
              onCancel: () {},
            ),
        ],
      ),
    ),
  );

  specimens(
    'confirm_dialog',
    title: 'Remove the tag “live”?',
    content: 'The tag is removed from this title for every member.',
    action: 'Remove',
  );
  specimens(
    'confirm_dialog_danger',
    title: 'Delete 2 items permanently?',
    content: 'Their folders and files are deleted. This cannot be undone.',
    action: 'Empty the trash',
    danger: true,
  );
}
