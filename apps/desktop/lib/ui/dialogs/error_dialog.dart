import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/infra/foreground.dart';
import '../../state/providers.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../shell/tasks_zone.dart';

/// Width of the dialog.
const _width = 640.0;

/// Height of the detail of an error, before it scrolls.
const _detailHeight = 360.0;

var _shown = false;

/// Shows the unexpected [error] over the application (SPEC §5.2): its
/// message and selectable stack trace, with "Copy" and "Open the logs". One
/// popup at a time: errors raised while it is open are only logged. The
/// popup of a foreground task waited for shows at once, under it.
void showErrorDialog(Object error, StackTrace? stack) {
  final binding = SchedulerBinding.instance;
  // Raised by a build: nothing can be opened before the end of the frame.
  if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
    binding.addPostFrameCallback((_) => showErrorDialog(error, stack));
    return;
  }
  final context = appNavigatorKey.currentContext;
  if (_shown || context == null) return;
  _shown = true;
  ProviderScope.containerOf(context, listen: false)
      .read(foregroundPhaseProvider.notifier)
      .ask(
        () => showGlassDialog<void>(context, (_) => ErrorDialog(error, stack)),
      )
      .whenComplete(() => _shown = false);
}

class ErrorDialog extends ConsumerWidget {
  const ErrorDialog(this.error, this.stack, {super.key});

  final Object error;
  final StackTrace? stack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final detail = '$error\n\n${stack ?? ''}'.trimRight();
    return AlertDialog(
      title: Text(l10n.unexpectedError),
      content: SizedBox(
        width: _width,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: _detailHeight),
          child: SingleChildScrollView(
            child: SelectableText(detail, style: context.readout),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: detail)),
          child: Text(l10n.copy),
        ),
        TextButton(
          onPressed: () =>
              ref.read(openFolderProvider)(ref.read(logFolderProvider)),
          child: Text(l10n.openLogs),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}
