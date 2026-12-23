@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:reaharvest/l10n/app_localizations.dart';
import 'package:reaharvest/ui/shell/reaper_open_dialog.dart';

import 'golden_harness.dart';

void main() {
  for (final (name, unknown, checking, retried) in [
    ('running', false, false, false),
    ('still_running', false, false, true),
    ('unknown', true, false, false),
  ]) {
    goldenTest(
      'reaper_open_dialog_$name',
      width: 600,
      (context) => Localizations.override(
        context: context,
        delegates: AppLocalizations.localizationsDelegates,
        child: ReaperOpenDialog(
          unknown: unknown,
          checking: checking,
          retried: retried,
          onRetry: () {},
          onCancel: () {},
          onConfirmClosed: () {},
        ),
      ),
    );
  }
}
