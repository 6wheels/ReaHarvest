import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../state/library_scans.dart';
import '../../theme/app_theme.dart';
import '../shell/over_library.dart';
import '../shell/studio_title_bar.dart';
import 'to_sort_list.dart';

/// Widest the list grows.
const _maxWidth = 720.0;

/// Opens the "To sort" page over the library (SPEC §5.2), on the card
/// [focus] first when set (the title detail, #84).
Future<void> openToSort(BuildContext context, {ToSortCard? focus}) =>
    Navigator.of(context)
        .push(overLibraryRoute((_) => ToSortPage(focus: focus)));

/// Issues of the libraries grouped by kind, with a counter per kind
/// (SPEC §5.2, §5.8 step 3), and a guided move for misplaced projects. Back
/// with the back button, Escape or the mouse back button.
class ToSortPage extends StatelessWidget {
  const ToSortPage({super.key, this.focus});

  /// The card shown first.
  final ToSortCard? focus;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BackNavigation(
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioTitleBar(
              location: l10n.toSort,
              onBack: () => Navigator.of(context).maybePop(),
              trailing: Consumer(
                builder: (context, ref, _) => Tooltip(
                  message: l10n.fullScanTooltip,
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        ref.read(libraryScansProvider).scanAll(full: true),
                    icon: const Icon(Icons.refresh_rounded, size: IconSize.m),
                    label: Text(l10n.fullScan),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _maxWidth),
                  child: ToSortList(focus: focus),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
