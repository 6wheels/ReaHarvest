import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import '../../l10n/app_localizations.dart';
import '../../state/library_catalog.dart';
import '../../state/pickers.dart';
import '../../theme/app_theme.dart';
import 'known_values_editor.dart';
import 'layout_choices.dart';
import '../common/path_row.dart';

import '../common/form_row.dart';

/// Adds a local library: folder, name, mode and organization (SPEC §5.1).
/// Calls [onAdded] once the library is configured and scanned.
class LibraryForm extends ConsumerStatefulWidget {
  const LibraryForm({
    super.key,
    required this.submitLabel,
    required this.onAdded,
  });

  final String submitLabel;
  final VoidCallback onAdded;

  @override
  ConsumerState<LibraryForm> createState() => _LibraryFormState();
}

class _LibraryFormState extends ConsumerState<LibraryForm> {
  final _name = TextEditingController();
  String? _folder;
  Library? _existing;

  /// The existing library holds titles: its layout cannot change.
  var _locked = false;

  /// Selected choice: a template, the free tree, or the current custom
  /// layout of an existing library.
  var _choice = LayoutTemplate.classic.index;
  LibraryProblem? _problem;
  var _busy = false;

  /// The folder, then its known values, are being discovered: no submit
  /// meanwhile. Two flags, so that a layout choice does not end the folder one.
  var _discoveringFolder = false;
  var _discoveringValues = false;

  bool get _discovering => _discoveringFolder || _discoveringValues;

  /// The folder holds projects: known values are asked (SPEC §3.1).
  var _hasProjects = false;

  /// Known values being checked, for [_layout]; null while not asked.
  List<KnownValue>? _values;

  /// Number of the latest known values request (see [_refreshValues]).
  var _valuesRequest = 0;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _chooseFolder() async {
    final folder = await ref.read(pickersProvider).folder(initial: _folder);
    if (folder == null) return;
    setState(() {
      _folder = folder;
      _discoveringFolder = true;
      // What the previous folder told is no longer known.
      _existing = null;
      _locked = false;
      _problem = null;
      _hasProjects = false;
      if (_name.text.trim().isEmpty) _name.text = p.basename(folder);
    });
    final service = ref.read(libraryCatalogProvider);
    Library? existing;
    var locked = false;
    LibraryProblem? problem;
    var hasProjects = false;
    try {
      existing = await service.existing(folder);
      if (existing != null && existing.mode != LibraryMode.local) {
        problem = LibraryProblem.unsupportedMode;
      } else {
        hasProjects = await service.hasProjects(folder);
        locked = existing != null && hasProjects;
      }
    } on LibraryException catch (e) {
      problem = e.problem;
    } finally {
      if (mounted && folder == _folder) {
        setState(() => _discoveringFolder = false);
      }
    }
    // Ignore a discovery outdated by another folder meanwhile.
    if (!mounted || folder != _folder) return;
    setState(() {
      _existing = existing;
      _locked = locked;
      _problem = problem;
      _hasProjects = hasProjects;
      if (existing != null) _choice = _choiceOf(existing.layout);
    });
    await _refreshValues();
  }

  /// Choice matching [layout]: a template, the free tree, or the custom one.
  static int _choiceOf(Layout? layout) {
    if (layout == null) return freeTreeChoice;
    for (final t in LayoutTemplate.values) {
      if (sameLayout(t.create(), layout)) return t.index;
    }
    return freeTreeChoice + 1;
  }

  /// Existing custom layout, offered as an extra choice.
  Layout? get _custom => switch (_existing?.layout) {
    final l? when _choiceOf(l) > freeTreeChoice => l,
    _ => null,
  };

  Layout? get _layout => _choice < freeTreeChoice
      ? LayoutTemplate.values[_choice].create()
      : _choice == freeTreeChoice
      ? null
      : _custom;

  /// Asks the known values of the intermediate levels when the folder holds
  /// projects, pre-filled from its folders, unless the existing library
  /// already declares them for this layout (SPEC §3.1, §5.1).
  Future<void> _refreshValues() async {
    // Only the latest request may set the values or end the discovery.
    final request = ++_valuesRequest;
    final layout = _layout;
    final declared = _existing?.knownValues ?? const [];
    final asked =
        _folder != null &&
        _hasProjects &&
        layout != null &&
        layout.levels.length > 1 &&
        !(declared.isNotEmpty && sameLayout(_existing?.layout, layout));
    if (!asked) {
      setState(() {
        _values = null;
        _discoveringValues = false;
      });
      return;
    }
    final folder = _folder;
    setState(() => _discoveringValues = true);
    try {
      final values = await ref
          .read(libraryCatalogProvider)
          .prefillKnownValues(folder!, layout);
      if (!mounted || request != _valuesRequest || folder != _folder) return;
      setState(() => _values = values);
    } finally {
      if (mounted && request == _valuesRequest) {
        setState(() => _discoveringValues = false);
      }
    }
  }

  void _choose(int choice) {
    setState(() => _choice = choice);
    _refreshValues();
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      await ref
          .read(libraryCatalogProvider)
          .addLocal(
            folder: _folder!,
            displayName: _name.text,
            layout: _layout,
            knownValues: _values ?? const [],
          );
      widget.onAdded();
    } on LibraryException catch (e) {
      if (mounted) setState(() => _problem = e.problem);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final canSubmit =
        _folder != null &&
        _problem == null &&
        !_busy &&
        !_discovering &&
        (_layout == null ||
            _values?.problemFor(_layout!.levels.length) == null);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormRow(
          label: l10n.libraryName,
          child: TextField(
            controller: _name,
            onSubmitted: (_) {
              if (canSubmit) unawaited(_submit());
            },
            decoration: const InputDecoration(isDense: true),
          ),
        ),
        PathRow(
          label: l10n.libraryFolder,
          value: _folder,
          placeholder: l10n.noFolder,
          onChoose: _chooseFolder,
        ),
        FormRow(
          label: l10n.libraryMode,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<LibraryMode>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: LibraryMode.local,
                    label: Text(l10n.modeLocal),
                  ),
                  ButtonSegment(
                    value: LibraryMode.cloud,
                    label: Text(l10n.modeCloud),
                    enabled: false,
                  ),
                  ButtonSegment(
                    value: LibraryMode.collab,
                    label: Text(l10n.modeCollab),
                    enabled: false,
                  ),
                ],
                selected: const {LibraryMode.local},
                onSelectionChanged: (_) {},
              ),
              const SizedBox(height: Space.xs),
              Text(
                l10n.modesComingSoon,
                style: text.bodySmall?.copyWith(color: c.muted),
              ),
            ],
          ),
        ),
        FormRow(
          label: l10n.libraryLayout,
          alignTop: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_existing != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.s),
                  child: Text(
                    _locked ? l10n.layoutLocked : l10n.existingLibrary,
                    style: text.bodySmall?.copyWith(color: c.muted),
                  ),
                ),
              LayoutChoices(
                choice: _choice,
                onChoose: _choose,
                locked: _locked,
                custom: _custom,
              ),
            ],
          ),
        ),
        if (_discovering)
          FormRow(
            label: l10n.knownValues,
            alignTop: true,
            child: const LinearProgressIndicator(),
          )
        else if ((_values, _layout) case (final values?, final layout?))
          FormRow(
            label: l10n.knownValues,
            alignTop: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.knownValuesHint,
                  style: text.bodySmall?.copyWith(color: c.muted),
                ),
                const SizedBox(height: Space.s),
                KnownValuesEditor(
                  layout: layout,
                  values: values,
                  onChanged: (v) => setState(() => _values = v),
                ),
              ],
            ),
          ),
        if (_problem case final problem?)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.m),
            child: Text(
              switch (problem) {
                LibraryProblem.unsupportedMode => l10n.errorUnsupportedMode,
                LibraryProblem.overlap => l10n.errorOverlap,
                LibraryProblem.invalidFile => l10n.errorInvalidFile,
                LibraryProblem.layoutLocked => l10n.layoutLocked,
              },
              style: text.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: canSubmit ? _submit : null,
            child: Text(widget.submitLabel),
          ),
        ),
      ],
    );
  }
}
