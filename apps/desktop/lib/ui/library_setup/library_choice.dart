import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../kit/kit.dart';

/// What the member does to get a first library (SPEC §5.1).
enum LibraryChoiceKind { join, organize, create }

/// The three ways to get a library, one checked at a time. Joining is shown
/// but disabled until it exists (M2).
class LibraryChoice extends StatelessWidget {
  const LibraryChoice({
    super.key,
    required this.value,
    required this.onChanged,
  });

  /// The checked choice, null while none is.
  final LibraryChoiceKind? value;
  final ValueChanged<LibraryChoiceKind> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceRow(
          selected: false,
          label: l10n.joinLibrary,
          hint: l10n.joinLibraryHint,
          onTap: null,
        ),
        ChoiceRow(
          selected: value == LibraryChoiceKind.organize,
          label: l10n.organizeFolder,
          hint: l10n.organizeFolderHint,
          onTap: () => onChanged(LibraryChoiceKind.organize),
        ),
        ChoiceRow(
          selected: value == LibraryChoiceKind.create,
          label: l10n.createLibraryChoice,
          hint: l10n.createLibraryChoiceHint,
          onTap: () => onChanged(LibraryChoiceKind.create),
        ),
      ],
    );
  }
}
