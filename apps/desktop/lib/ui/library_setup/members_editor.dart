import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

import '../../l10n/app_localizations.dart';
import '../../state/library_catalog.dart';
import '../../state/providers.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';

/// Width of the dialog.
const _width = 420.0;

/// Edits the declared members of the library [entry] (SPEC §6.5).
Future<void> showMembers(BuildContext context, LibraryEntry entry) =>
    showGlassDialog(context, (_) => _MembersDialog(entry));

/// Whether the names of [members] are all filled and used once (case ignored).
bool membersValid(List<Member> members) =>
    [for (var i = 0; i < members.length; i++) _nameProblem(members, i)]
        .every((p) => p == null);

enum _NameProblem { missing, used }

/// Problem of the name of member [i]: empty, or used by an earlier member.
_NameProblem? _nameProblem(List<Member> members, int i) {
  final name = members[i].name.trim().toLowerCase();
  if (name.isEmpty) return _NameProblem.missing;
  final earlier = members
      .take(i)
      .any((m) => m.name.trim().toLowerCase() == name);
  return earlier ? _NameProblem.used : null;
}

/// The list of members to edit: a name field each, added and removed
/// freely, except the member [lockedId], which cannot be removed (its name
/// can be changed). [onChanged] gets the members after each edit; [initial]
/// is only read once.
class MembersEditor extends StatefulWidget {
  const MembersEditor({
    super.key,
    required this.initial,
    required this.onChanged,
    this.onSubmitted,
    this.lockedId,
  });

  final List<Member> initial;
  final ValueChanged<List<Member>> onChanged;

  /// Called on Enter in a name field; null when there is nothing to go on.
  final VoidCallback? onSubmitted;
  final MemberId? lockedId;

  @override
  State<MembersEditor> createState() => _MembersEditorState();
}

class _MembersEditorState extends State<MembersEditor> {
  /// Members added by the user: their name field takes the focus.
  final _added = <MemberId>{};

  late final List<(MemberId, TextEditingController)> _members = [
    for (final m in widget.initial) (m.id, TextEditingController(text: m.name)),
  ];

  @override
  void dispose() {
    for (final (_, name) in _members) {
      name.dispose();
    }
    super.dispose();
  }

  List<Member> get _current => [
    for (final (id, name) in _members) Member(id, name.text.trim()),
  ];

  void _changed() {
    setState(() {});
    widget.onChanged(_current);
  }

  void _add() {
    final id = MemberId.generate();
    _added.add(id);
    _members.add((id, TextEditingController()));
    _changed();
  }

  void _remove(int i) {
    final (id, name) = _members.removeAt(i);
    _added.remove(id);
    name.dispose();
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final current = _current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.membersHint,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.colors.muted),
        ),
        for (final (i, (id, name)) in _members.indexed)
          Padding(
            key: ValueKey(id),
            padding: const EdgeInsets.only(top: Space.s),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: name,
                    autofocus: _added.contains(id),
                    onChanged: (_) => _changed(),
                    onSubmitted: (_) => widget.onSubmitted?.call(),
                    decoration: InputDecoration(
                      labelText: l10n.memberName,
                      errorText: switch (_nameProblem(current, i)) {
                        _NameProblem.missing => l10n.memberNameMissing,
                        _NameProblem.used => l10n.memberNameUsed,
                        null => null,
                      },
                      isDense: true,
                    ),
                  ),
                ),
                if (id != widget.lockedId)
                  IconButton(
                    tooltip: l10n.removeMember,
                    onPressed: () => _remove(i),
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
            ),
          ),
        const SizedBox(height: Space.s),
        OutlinedButton.icon(
          onPressed: _add,
          icon: const Icon(Icons.add_rounded),
          label: Text(l10n.addMember),
        ),
      ],
    );
  }
}

class _MembersDialog extends ConsumerStatefulWidget {
  const _MembersDialog(this.entry);

  final LibraryEntry entry;

  @override
  ConsumerState<_MembersDialog> createState() => _MembersDialogState();
}

class _MembersDialogState extends ConsumerState<_MembersDialog> {
  /// Members being edited; null while loading.
  List<Member>? _members;

  @override
  void initState() {
    super.initState();
    ref.read(libraryCatalogProvider).membersOf(widget.entry).then((members) {
      if (!mounted) return;
      // The person preparing the library is proposed as the first member.
      final identity = ref.read(settingsProvider).identity;
      setState(() {
        _members = members.isEmpty
            ? [Member(identity.memberId, identity.displayName)]
            : members;
      });
    });
  }

  void _save() {
    Navigator.of(context).pop();
    ref.read(libraryCatalogProvider).setMembers(widget.entry, _members!);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final members = _members;
    return AlertDialog(
      title: Text('${l10n.members} · ${widget.entry.displayName}'),
      content: SizedBox(
        width: _width,
        child: members == null
            ? const BusyLight()
            : SingleChildScrollView(
                child: MembersEditor(
                  initial: members,
                  onChanged: (m) => setState(() => _members = m),
                  onSubmitted: () {
                    if (_members case final m? when membersValid(m)) _save();
                  },
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: members != null && membersValid(members) ? _save : null,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
