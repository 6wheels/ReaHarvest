import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';

/// Width of the dialog.
const _width = 440.0;

/// Asks to quit REAPER before a project is changed (SPEC §5.7): "Retry" and
/// "Cancel"; when the state of REAPER is [unknown], also a confirmation that
/// it is closed. Takes the focus on "Retry", and gives it back there after
/// each check.
class ReaperOpenDialog extends StatefulWidget {
  const ReaperOpenDialog({
    required this.unknown,
    required this.checking,
    required this.retried,
    required this.onRetry,
    required this.onCancel,
    required this.onConfirmClosed,
    super.key,
  });

  /// The check could not tell, else REAPER runs.
  final bool unknown;

  /// A check runs: only "Cancel" is enabled.
  final bool checking;

  /// A retry changed nothing: said under the text.
  final bool retried;

  final VoidCallback onRetry;
  final VoidCallback onCancel;
  final VoidCallback onConfirmClosed;

  @override
  State<ReaperOpenDialog> createState() => _ReaperOpenDialogState();
}

class _ReaperOpenDialogState extends State<ReaperOpenDialog> {
  final _retry = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusRetry();
  }

  @override
  void didUpdateWidget(ReaperOpenDialog old) {
    super.didUpdateWidget(old);
    if (old.checking && !widget.checking) _focusRetry();
  }

  /// Once the button is there and enabled.
  void _focusRetry() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _retry.requestFocus();
  });

  @override
  void dispose() {
    _retry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final unknown = widget.unknown;
    return AlertDialog(
      title: Text(unknown ? l10n.reaperUnknownTitle : l10n.reaperOpenTitle),
      content: SizedBox(
        width: _width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Space.s,
          children: [
            Text(unknown ? l10n.reaperUnknownHint : l10n.reaperOpenHint),
            if (widget.retried)
              Text(unknown ? l10n.reaperStillUnknown : l10n.reaperStillOpen),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: widget.onCancel, child: Text(l10n.cancel)),
        if (unknown)
          TextButton(
            onPressed: widget.checking ? null : widget.onConfirmClosed,
            child: Text(l10n.reaperClosedContinue),
          ),
        FilledButton(
          focusNode: _retry,
          onPressed: widget.checking ? null : widget.onRetry,
          child: Text(l10n.retry),
        ),
      ],
    );
  }
}
