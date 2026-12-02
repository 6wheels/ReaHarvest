import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import '../l10n/app_localizations.dart';
import '../state/library_catalog.dart';
import '../state/pickers.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import 'known_values_editor.dart';
import 'layout_choices.dart';
import 'members_editor.dart';
import 'over_library.dart';
import 'path_row.dart';
import 'studio_title_bar.dart';
import 'to_sort/to_sort_page.dart';

/// Widest a step of the wizard grows.
const _maxWidth = 620.0;

/// Number of steps of the wizard.
const _steps = 5;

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

/// The wizard that organizes the folder of a band as a `collab` library
/// (SPEC §5.1, §5.8 step 1): name; repository and workspace folders;
/// members; layout and known values; summary. Nothing is written before
/// the last step. [onCancel] is called by Back on the first step, [onDone]
/// once the library is added and its scan started.
class OrganizeWizard extends ConsumerStatefulWidget {
  const OrganizeWizard({
    super.key,
    required this.onCancel,
    required this.onDone,
  });

  final VoidCallback onCancel;
  final ValueChanged<LibraryEntry> onDone;

  @override
  ConsumerState<OrganizeWizard> createState() => _OrganizeWizardState();
}

class _OrganizeWizardState extends ConsumerState<OrganizeWizard> {
  final _name = TextEditingController();
  var _step = 0;

  String? _repository;
  String? _workspace;
  OrganizeProblem? _problem;

  /// The folders are being checked.
  var _checking = false;
  late List<Member> _members = [
    Member(
      ref.read(settingsProvider).identity.memberId,
      ref.read(settingsProvider).identity.displayName,
    ),
  ];
  var _layoutChoice = LayoutTemplate.classic.index;

  /// Known values for the current layout; null until discovered.
  List<KnownValue>? _values;
  var _discovering = false;

  /// Number of the latest discovery, to ignore an outdated one.
  var _discovery = 0;

  var _busy = false;

  /// Why the last "Organize" failed: the files written before, or null.
  List<String>? _failedAfter;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Layout get _layout => LayoutTemplate.values[_layoutChoice].create();

  bool get _hasValues => _layout.levels.length > 1;

  Future<void> _choose({required bool repository}) async {
    final pickers = ref.read(pickersProvider);
    final folder = await pickers.folder(
      initial: repository ? _repository : _workspace,
    );
    if (folder == null) return;
    setState(() {
      if (repository) {
        _repository = folder;
        // The values found in another folder no longer apply.
        _values = null;
      } else {
        _workspace = folder;
      }
      // The folders are checked once the repository is chosen.
      _checking = _repository != null;
    });
    final repositoryFolder = _repository;
    if (repositoryFolder == null) return;
    final problem = await ref
        .read(libraryCatalogProvider)
        .checkOrganizeFolders(repositoryFolder, _workspace);
    if (!mounted ||
        (repository ? folder != _repository : folder != _workspace)) {
      return;
    }
    setState(() {
      _problem = problem;
      _checking = false;
    });
  }

  Future<void> _discover() async {
    final request = ++_discovery;
    final layout = _layout;
    if (layout.levels.length < 2) {
      setState(() {
        _values = null;
        _discovering = false;
      });
      return;
    }
    setState(() => _discovering = true);
    try {
      final values = await ref
          .read(libraryCatalogProvider)
          .prefillKnownValues(_repository!, layout);
      if (!mounted || request != _discovery) return;
      setState(() => _values = values);
    } finally {
      if (mounted && request == _discovery) {
        setState(() => _discovering = false);
      }
    }
  }

  void _chooseLayout(int choice) {
    setState(() {
      _layoutChoice = choice;
      _values = null;
    });
    _discover();
  }

  void _next() {
    setState(() => _step++);
    // Known values are read when the step opens, once per layout.
    if (_step == 3 && _values == null) _discover();
  }

  void _back() {
    if (_step == 0) return widget.onCancel();
    setState(() {
      _step--;
      _failedAfter = null;
    });
  }

  Future<void> _organize() async {
    final identity = ref.read(settingsProvider).identity;
    setState(() {
      _busy = true;
      _failedAfter = null;
    });
    try {
      final entry = await ref
          .read(libraryCatalogProvider)
          .organize(
            displayName: _name.text,
            repository: _repository!,
            workspace: _workspace!,
            layout: _layout,
            knownValues: _hasValues ? _values ?? const [] : const [],
            members: _members,
            creator: identity.memberId,
          );
      widget.onDone(entry);
    } on OrganizeException catch (e) {
      if (mounted) {
        setState(() {
          _problem = e.problem;
          _step = 1;
        });
      }
    } on OrganizeFailure catch (e) {
      if (mounted) setState(() => _failedAfter = e.written);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Whether the current step can be left forward.
  bool get _canContinue => switch (_step) {
    0 => _name.text.trim().isNotEmpty,
    1 =>
      _name.text.trim().isNotEmpty &&
          _repository != null &&
          _workspace != null &&
          _problem == null &&
          !_checking,
    2 => _members.isNotEmpty && membersValid(_members),
    3 =>
      !_discovering &&
          (!_hasValues ||
              (_values != null &&
                  _values!.problemFor(_layout.levels.length) == null)),
    _ => !_busy,
  };

  String _problemText(AppLocalizations l10n, OrganizeProblem problem) =>
      switch (problem) {
        OrganizeProblem.sameFolder => l10n.organizeSameFolder,
        OrganizeProblem.nested => l10n.organizeNested,
        OrganizeProblem.overlap => l10n.errorOverlap,
        OrganizeProblem.alreadyLibrary => l10n.organizeAlreadyLibrary,
        OrganizeProblem.invalidFile => l10n.errorInvalidFile,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final error = text.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.error,
    );

    final (title, hint, body) = switch (_step) {
      0 => (
        l10n.organizeNameTitle,
        l10n.organizeNameHint,
        TextField(
          controller: _name,
          autofocus: true,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: l10n.libraryName),
        ),
      ),
      1 => (
        l10n.organizeFoldersTitle,
        l10n.organizeFoldersHint,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PathRow(
              label: l10n.repositoryFolder,
              value: _repository,
              placeholder: l10n.noFolder,
              onChoose: () => _choose(repository: true),
            ),
            PathRow(
              label: l10n.workspaceFolder,
              value: _workspace,
              placeholder: l10n.noFolder,
              onChoose: () => _choose(repository: false),
            ),
            if (_problem case final problem?)
              Text(_problemText(l10n, problem), style: error),
          ],
        ),
      ),
      2 => (
        l10n.members,
        l10n.organizeMembersHint,
        MembersEditor(
          initial: _members,
          lockedId: ref.read(settingsProvider).identity.memberId,
          onChanged: (members) => setState(() => _members = members),
        ),
      ),
      3 => (
        l10n.libraryLayout,
        l10n.organizeLayoutHint,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutChoices(
              choice: _layoutChoice,
              onChoose: _chooseLayout,
              allowFreeTree: false,
            ),
            if (_discovering)
              const LinearProgressIndicator()
            else if (_values case final values?) ...[
              Padding(
                padding: const EdgeInsets.only(top: Space.s),
                child: Text(
                  l10n.knownValuesHint,
                  style: text.bodySmall?.copyWith(color: c.muted),
                ),
              ),
              const SizedBox(height: Space.s),
              KnownValuesEditor(
                layout: _layout,
                values: values,
                onChanged: (v) => setState(() => _values = v),
              ),
            ],
          ],
        ),
      ),
      _ => (
        l10n.organizeSummaryTitle,
        l10n.organizeSummaryHint,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FormRow(label: l10n.libraryName, child: Text(_name.text.trim())),
            FormRow(label: l10n.repositoryFolder, child: Text(_repository!)),
            FormRow(label: l10n.workspaceFolder, child: Text(_workspace!)),
            FormRow(
              label: l10n.members,
              child: Text(_members.map((m) => m.name).join(', ')),
            ),
            FormRow(
              label: l10n.libraryLayout,
              child: Text(layoutLevelsLabel(l10n, _layout)),
            ),
            if (_hasValues)
              FormRow(
                label: l10n.knownValues,
                child: Text('${(_values ?? const []).paths.length}'),
              ),
            if (_failedAfter case final written?)
              Text(
                written.isEmpty
                    ? l10n.organizeFailedNothing
                    : l10n.organizeFailed(written.join('\n')),
                style: error,
              ),
          ],
        ),
      ),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.stepOf(_step + 1, _steps).toUpperCase(),
          style: text.labelSmall?.copyWith(
            color: c.muted,
            letterSpacing: Tracking.wide,
          ),
        ),
        const SizedBox(height: Space.s),
        Text(title, style: text.headlineSmall),
        const SizedBox(height: Space.s),
        Text(hint, style: text.bodyLarge?.copyWith(color: c.muted)),
        const SizedBox(height: Space.l),
        body,
        const SizedBox(height: Space.l),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: Space.s,
          children: [
            TextButton(onPressed: _busy ? null : _back, child: Text(l10n.back)),
            FilledButton(
              onPressed: _canContinue
                  ? (_step == _steps - 1 ? _organize : _next)
                  : null,
              child: Text(
                _step == _steps - 1 ? l10n.organizeAction : l10n.continueAction,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
