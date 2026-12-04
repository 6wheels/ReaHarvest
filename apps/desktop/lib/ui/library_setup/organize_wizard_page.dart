import 'organize_wizard.dart';

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../shell/over_library.dart';
import '../shell/studio_title_bar.dart';
import '../to_sort/to_sort_page.dart';

/// Widest a step of the wizard grows.
const _maxWidth = 620.0;

/// Opens the wizard "Organize a collaboration folder" as a page over the
/// library (SPEC §5.1, §5.8 step 1); once the folder is organized, "To
/// sort" takes its place.
Future<void> openOrganizeWizard(NavigatorState navigator) =>
    navigator.push(overLibraryRoute((_) => const OrganizeWizardPage()));

/// [OrganizeWizard] as a page over the library.
class OrganizeWizardPage extends StatelessWidget {
  const OrganizeWizardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BackNavigation(
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            StudioTitleBar(
              location: l10n.organizeFolder,
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(Space.xl),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _maxWidth),
                    child: OrganizeWizard(
                      onCancel: () => Navigator.of(context).maybePop(),
                      onDone: (_) => Navigator.of(context).pushReplacement(
                        overLibraryRoute((_) => const ToSortPage()),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
