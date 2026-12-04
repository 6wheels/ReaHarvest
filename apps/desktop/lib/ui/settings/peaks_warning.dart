import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/reaper.dart';
import '../../theme/app_theme.dart';

/// Non-blocking warning when REAPER stores peak files next to the projects.
class PeaksWarning extends ConsumerWidget {
  const PeaksWarning({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final peaks = ref.watch(peaksPreferenceProvider).value;
    final c = context.colors;
    return AnimatedSize(
      duration: Motion.medium,
      curve: Motion.curve,
      child: peaks == null || peaks.isRecommended
          ? const SizedBox(width: double.infinity)
          : Container(
              padding: const EdgeInsets.all(Space.m),
              decoration: BoxDecoration(
                color: c.accent.withValues(alpha: Alpha.faint),
                borderRadius: BorderRadius.circular(Radii.s),
                border: Border.all(
                  color: c.accent.withValues(alpha: Alpha.soft),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.lightbulb_outline_rounded, color: c.accent),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Text(
                      AppLocalizations.of(context).peaksWarning,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
