import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import '../../l10n/app_localizations.dart';
import '../../state/library_catalog.dart';
import '../../state/providers.dart';
import '../../state/tasks.dart';
import '../../state/version_actions.dart';
import '../../theme/app_theme.dart';
import '../common/formats.dart';
import '../kit/kit.dart';
import '../common/labels.dart';
import '../common/project_actions.dart';
import 'version_ui_actions.dart';

/// Width of the dialog.
const _width = 440.0;

/// Width of the drop-down choosing a template, on the line of its choice.
const _templateWidth = 160.0;

/// Source of a new version.
enum _Source { blank, template, duplicate }

/// Asks for a new version of [title] (blank, from a template, or a copy of
/// [selected]) and creates it; a copy of [selected] first when [duplicate].
/// Returns its [Version.fileName], null when cancelled.
Future<String?> showNewVersionDialog(
  BuildContext context,
  Title title,
  Version? selected, {
  bool duplicate = false,
}) => showGlassDialog<String>(
  context,
  (_) => _NewVersionDialog(title, selected, duplicate: duplicate),
);

class _NewVersionDialog extends ConsumerStatefulWidget {
  const _NewVersionDialog(this.title, this.selected, {required this.duplicate});

  final Title title;
  final Version? selected;
  final bool duplicate;

  @override
  ConsumerState<_NewVersionDialog> createState() => _NewVersionDialogState();
}

class _NewVersionDialogState extends ConsumerState<_NewVersionDialog> {
  final _label = TextEditingController();
  late final _name = TextEditingController(text: _suggested);
  late var _source = widget.duplicate && widget.selected != null
      ? _Source.duplicate
      : _Source.blank;
  String? _template;

  /// Whether a copy opens in REAPER right after, saved in the settings.
  late var _openAfter = ref.read(settingsProvider).openAfterDuplicate;

  /// The file name follows the label until edited by hand.
  var _nameEdited = false;

  /// The label is required: its error shows once it has been typed in.
  var _labelEdited = false;
  var _busy = false;

  String get _suggested =>
      suggestedVersionName(titleName(widget.title), _label.text);

  @override
  void dispose() {
    _label.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final l10n = AppLocalizations.of(context);
    if (versionNameError(l10n, widget.title, _name.text) != null) return;
    final navigator = Navigator.of(context);
    final tasks = ref.read(tasksProvider.notifier);
    final duplicating = _source == _Source.duplicate;
    setState(() => _busy = true);
    try {
      final name = await ref
          .read(versionActionsProvider)
          .addVersion(
            widget.title,
            versionNameOf(_name.text),
            _label.text,
            source: _source == _Source.duplicate ? widget.selected : null,
            template: _source == _Source.template ? _template : null,
          );
      if (duplicating) {
        // The duplicate is made: a failure to remember the choice does not
        // cancel it.
        try {
          await ref
              .read(settingsProvider.notifier)
              .change((s) => s.copyWith(openAfterDuplicate: _openAfter));
        } on Object catch (e) {
          fail(tasks, l10n, e);
        }
      }
      if (duplicating && _openAfter && mounted) await _open(name);
      navigator.pop(name);
    } on Object catch (e) {
      fail(tasks, l10n, e);
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens the version [fileName] just created, found in the rescanned
  /// title.
  Future<void> _open(String fileName) async {
    final title = ref
        .read(titlesProvider)
        .where((t) => t.id == widget.title.id)
        .firstOrNull;
    final version = title?.versions
        .where((v) => v.fileName == fileName)
        .firstOrNull;
    if (title != null && version != null) {
      await openVersionInReaper(context, ref, title, version);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final templates =
        ref.watch(projectTemplatesProvider(widget.title.libraryId)).value ??
        const <String>[];
    // Shown only when written: the library declares the local member.
    final owner = ref.watch(localOwnerProvider(widget.title.libraryId)) == null
        ? null
        : ref.watch(settingsProvider.select((s) => s.identity.displayName));
    final selected = widget.selected;
    final error = versionNameError(l10n, widget.title, _name.text);
    final labelMissing = _label.text.trim().isEmpty;
    final ready =
        !_busy &&
        error == null &&
        !labelMissing &&
        (_source != _Source.template || _template != null);
    Widget source(
      _Source value,
      String label, {
      String? hint,
      bool? enabled,
      Widget? trailing,
    }) => ChoiceRow(
      selected: _source == value,
      label: label,
      hint: hint,
      trailing: trailing,
      onTap: (enabled ?? true)
          ? () => setState(() {
              _source = value;
              // The first template is chosen with the source.
              if (value == _Source.template) {
                _template ??= templates.firstOrNull;
              }
            })
          : null,
    );
    return AlertDialog(
      title: Text(
        widget.duplicate ? l10n.duplicateVersionTitle : l10n.newVersion,
      ),
      content: SizedBox(
        width: _width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              spacing: Space.s,
              children: [
                source(
                  _Source.blank,
                  l10n.versionSourceBlank,
                  hint: l10n.versionSourceBlankHint,
                ),
                // The template is chosen on its own line: the dialog keeps
                // its size.
                source(
                  _Source.template,
                  l10n.versionSourceTemplate,
                  hint: templates.isEmpty
                      ? l10n.noTemplate
                      : l10n.versionSourceTemplateHint,
                  enabled: templates.isNotEmpty,
                  trailing: templates.isEmpty
                      ? null
                      : SizedBox(
                          width: _templateWidth,
                          child: Dropdown<String>(
                            enabled: _source == _Source.template,
                            value: _template,
                            options: {
                              for (final t in templates)
                                t: p.basenameWithoutExtension(t),
                            },
                            onChanged: (v) => setState(() => _template = v),
                          ),
                        ),
                ),
                if (selected != null)
                  source(
                    _Source.duplicate,
                    l10n.versionSourceDuplicate(versionName(selected)),
                    hint: l10n.versionSourceDuplicateHint,
                  ),
              ],
            ),
            if (_source == _Source.duplicate)
              CheckRow(
                value: _openAfter,
                label: l10n.openAfterDuplicate,
                onChanged: _busy ? null : (v) => setState(() => _openAfter = v),
              ),
            const SizedBox(height: Space.s),
            TextField(
              controller: _label,
              autofocus: true,
              onChanged: (_) => setState(() {
                _labelEdited = true;
                if (!_nameEdited) _name.text = _suggested;
              }),
              decoration: InputDecoration(
                labelText: l10n.versionLabel,
                // Room kept for the error: the dialog keeps its size.
                helperText: ' ',
                errorText: _labelEdited && labelMissing
                    ? l10n.labelRequired
                    : null,
                isDense: true,
              ),
            ),
            const SizedBox(height: Space.s),
            TextField(
              controller: _name,
              onChanged: (_) => setState(() => _nameEdited = true),
              onSubmitted: (_) => ready ? _create() : null,
              decoration: InputDecoration(
                labelText: l10n.versionFolderName,
                helperText: ' ',
                errorText: error,
                isDense: true,
              ),
            ),
            if (owner != null) ...[
              const SizedBox(height: Space.s),
              Text(
                l10n.filterValue(l10n.filterOwner, owner),
                style: text.bodySmall?.copyWith(color: c.muted),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: ready ? _create : null,
          // The action chosen: a copy or a new version.
          child: BusyLabel(
            _source == _Source.duplicate
                ? actionLabel(l10n.duplicateVersion)
                : l10n.newVersion,
            busy: _busy,
          ),
        ),
      ],
    );
  }
}
