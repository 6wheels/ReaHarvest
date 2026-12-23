import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Title;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';

import '../../l10n/app_localizations.dart';
import '../../state/library_catalog.dart';
import '../../state/migration_actions.dart';
import '../../state/navigation.dart';
import '../../state/providers.dart';
import '../../state/tasks.dart';
import '../../theme/app_theme.dart';
import '../kit/kit.dart';
import '../common/labels.dart';
import '../common/measured_list.dart';
import '../common/project_actions.dart';
import '../dialogs/report_dialog.dart';
import '../versions/version_ui_actions.dart' show confirm;
import 'candidate_card.dart';
import 'fix_dialog.dart';
import 'move_project_dialog.dart';
import 'outside_file.dart';
import 'to_sort_item.dart';
import 'version_fields.dart';

/// The card of the title candidate whose folder is the path, in the root of
/// a library.
typedef ToSortCard = (FixRoot, String);

/// Statuses of the libraries (SPEC §5.9: the provided list until #47).
Map<String, String> _statuses(AppLocalizations l10n) => {
  for (final s in Title.defaultStatuses) s: statusLabel(l10n, s),
};

/// The card of a title candidate: the candidate, as last scanned, and what
/// the user chose on it. The fix proposed is computed once per scan and
/// per choice of the ancestor move, not at every build.
final class _Choices {
  _Choices(this.library, this.candidate, this.statuses) {
    final proposed = _proposed();
    versions.addAll({for (final v in proposed.versions) v.source: v});
    sameStatus = {for (final v in proposed.versions) v.status}.length <= 1;
    status = proposed.versions.firstOrNull?.status;
  }

  ToSortLibrary library;
  ScanCandidate candidate;
  final Map<String, String> statuses;

  /// The versions with their label, folder, member and status, by source.
  final versions = <String, FixVersion>{};

  /// Whether the misplaced ancestors move along with the title.
  var moveAncestors = true;
  var force = false;

  /// Whether [status] goes to every version.
  late bool sameStatus;
  String? status;

  /// The fix proposed for [candidate], by [moveAncestors].
  final _proposals = <bool, MigrationFix>{};

  /// Takes the [candidate] of a new scan of [library].
  void rescanned(ToSortLibrary library, ScanCandidate candidate) {
    if (identical(candidate, this.candidate)) return;
    this.library = library;
    this.candidate = candidate;
    _proposals.clear();
  }

  MigrationFix _proposed() => _proposals[moveAncestors] ??= proposeFix(
    candidate,
    library.library,
    nodes: library.scan.nodes,
    statusLabels: statuses,
    moveAncestors: moveAncestors,
  );

  /// [version] as stored: edited by the user, else as proposed (without
  /// the common status).
  FixVersion stored(FixVersion version) =>
      versions[version.source] ??
      _proposed().versions
          .where((v) => v.source == version.source)
          .firstOrNull ??
      version;

  /// The fix with the choices of the user.
  MigrationFix fix() {
    final proposed = _proposed();
    return proposed.withChoices(
      versions: [
        for (final v in proposed.versions)
          switch (versions[v.source]) {
            final chosen? when sameStatus => chosen.withChoices(
              folder: chosen.folder,
              label: chosen.label,
              owner: chosen.owner,
              status: status,
            ),
            final chosen? => chosen,
            null when sameStatus => v.withChoices(
              folder: v.folder,
              label: v.label,
              owner: v.owner,
              status: status,
            ),
            null => v,
          },
      ],
      force: force,
    );
  }

  /// Whether every version of the fix has a label and a valid folder name.
  bool get isValid => fix().versions.every(
    (v) => v.label.trim().isNotEmpty && isValidFolderName(v.folder),
  );
}

/// The "To sort" page (SPEC §5.2, §5.8 steps 3 and 4): one card per title
/// candidate with a problem, its fix, its versions and their fields; the
/// files outside any title, each attached to a title; the unreadable files,
/// listed only. Cards can be selected ("Fix…" fixes the selected ones, all
/// of them when none is), the selection kept through a rescan for the cards
/// still there. A change on a card rebuilds that card and the counter
/// only.
class ToSortList extends ConsumerStatefulWidget {
  const ToSortList({super.key, this.focus});

  /// The card shown first, when it is there.
  final ToSortCard? focus;

  @override
  ConsumerState<ToSortList> createState() => _ToSortListState();
}

class _ToSortListState extends ConsumerState<ToSortList> {
  final _selected = <ToSortCard>{};
  final _choices = <ToSortCard, _Choices>{};

  /// Bumped by every change on a card: the counter and "Fix…" follow.
  final _edits = ValueNotifier(0);

  @override
  void dispose() {
    _edits.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final muted = context.type.caption.copyWith(color: context.colors.muted);
    final libraries = ref.watch(toSortProvider);
    final me = ref.watch(settingsProvider.select((s) => s.identity.memberId));
    final multiple = libraries.length > 1;
    final statuses = _statuses(l10n);
    final size = _Sizes(context);
    final cards = <MeasuredItem>[];
    final shown = <ToSortCard, _Choices>{};
    // The cards the member can fix: not those of a repository organized by
    // another member (SPEC §5.8 step 6).
    final fixable = <ToSortCard, _Choices>{};
    final notices = <MeasuredItem>[];
    final finishing = <ToSortLibrary>[];
    final outside = <MeasuredItem>[];
    final unreadable = <MeasuredItem>[];
    final others = <MeasuredItem>[];
    for (final library in libraries) {
      final id = (library.entry.id, library.source);
      final name = multiple ? _rootName(l10n, library) : null;
      final scan = library.scan;
      final locked =
          library.source == RootKind.repository &&
          !canFixRepository(library.library, me);
      if (locked) {
        notices.add((
          key: ('creatorOnly', id),
          estimate: size.caption + Space.m,
          child: _creatorOnly(context, library),
        ));
      } else if (library.source == RootKind.repository &&
          library.library.collab?.ready == false) {
        finishing.add(library);
      }
      for (final candidate in scan.candidates) {
        if (!shownToSort(library.source, candidate)) continue;
        final key = (id, candidate.root);
        final choices = (_choices[key] ??= _Choices(
          library,
          candidate,
          statuses,
        ))..rescanned(library, candidate);
        shown[key] = choices;
        if (!locked) fixable[key] = choices;
        final tile = _CandidateTile(
          key: ValueKey(key),
          choices: choices,
          library: name,
          selected: _selected.contains(key),
          onSelected: (on) =>
              setState(() => on ? _selected.add(key) : _selected.remove(key)),
          onEdited: () => _edits.value++,
          onMove: (version) => _moveProject(context, choices, version),
        );
        cards.add((
          key: key,
          estimate: size.card(choices, library: name),
          child: locked ? IgnorePointer(key: ValueKey(key), child: tile) : tile,
        ));
      }
      final titles = [for (final t in scan.titles) t.path]..sort();
      for (final path in [
        for (final i
            in scan.issues.items[ReportKind.fileOutsideTitle] ??
                const <ReportItem>[])
          i.path,
        ...scan.orphanNodes,
      ]..sort()) {
        final file = OutsideFile(
          key: ValueKey(('outside', id, path)),
          path: path,
          titles: titles,
          library: name,
          onAttach: (title) => _run(context, {
            id: [AttachFile(path, title)],
          }),
        );
        outside.add((
          key: ('outside', id, path),
          estimate: size.outside(path, library: name),
          child: locked ? IgnorePointer(child: file) : file,
        ));
      }
      for (final path in scan.corrupted) {
        unreadable.add((
          key: ('unreadable', id, path),
          estimate: size.plain(path, library: name),
          child: _plain(path, name),
        ));
      }
      // Issues of folders outside any candidate (a node file naming
      // another level).
      final inCards = {
        for (final c in scan.candidates)
          for (final (kind, items) in c.issues.sections)
            for (final i in items) (kind, i.path),
      };
      // An item of the same kind and path shows the same: listed once.
      final listed = <(ReportKind, String)>{};
      for (final (kind, items) in scan.issues.sections) {
        if (kind == ReportKind.fileOutsideTitle) continue;
        for (final item in items) {
          if (inCards.contains((kind, item.path)) ||
              !listed.add((kind, item.path))) {
            continue;
          }
          others.add((
            key: ('other', id, kind, item.path),
            estimate: size.plain(item.path, library: name, detail: true),
            child: _plain(item.path, name, detail: reportKindLabel(l10n, kind)),
          ));
        }
      }
    }
    for (final library in finishing) {
      notices.add((
        key: ('finish', library.entry.id),
        estimate: Sizes.field + Space.m,
        child: _finishButton(
          context,
          library,
          finishing.length > 1 ? library.entry.displayName : null,
        ),
      ));
    }
    if (widget.focus case final focus?) {
      final at = cards.indexWhere((c) => c.key == focus);
      if (at > 0) cards.insert(0, cards.removeAt(at));
    }
    // A card gone from the scan forgets its choices and its selection.
    _choices.removeWhere((key, _) => !shown.containsKey(key));
    _selected.removeWhere((key) => !shown.containsKey(key));
    final empty =
        cards.isEmpty &&
        outside.isEmpty &&
        unreadable.isEmpty &&
        others.isEmpty;
    // The head of a section: its label and its hint.
    List<MeasuredItem> section(String key, String label, String hint) => [
      (
        key: (key, 'gap'),
        estimate: Space.l,
        child: const SizedBox(height: Space.l),
      ),
      (key: (key, 'label'), estimate: size.legend, child: SectionLabel(label)),
      (
        key: (key, 'gapXs'),
        estimate: Space.xs,
        child: const SizedBox(height: Space.xs),
      ),
      (
        key: (key, 'hint'),
        estimate: size.caption,
        child: Text(hint, style: muted),
      ),
    ];
    return MeasuredList(
      padding: const EdgeInsets.all(Space.l),
      items: [
        ...notices,
        if (!empty)
          (
            key: 'hint',
            estimate: size.caption,
            child: Text(l10n.toSortHint, style: muted),
          ),
        if (cards.isNotEmpty) ...[
          (
            key: 'cardsGap',
            estimate: Space.m,
            child: const SizedBox(height: Space.m),
          ),
          if (fixable.isNotEmpty)
            (
              key: 'header',
              estimate: Sizes.field,
              child: ValueListenableBuilder(
                valueListenable: _edits,
                builder: (context, _, _) => _header(context, fixable),
              ),
            ),
          ...cards,
        ],
        if (outside.isNotEmpty) ...[
          ...section(
            'outside',
            '${l10n.outsideFilesTitle} · ${outside.length}',
            l10n.outsideFilesHint,
          ),
          ...outside,
        ],
        if (others.isNotEmpty) ...[
          ...section(
            'others',
            '${l10n.toSort} · ${others.length}',
            l10n.toSortFolderHint,
          ),
          ...others,
        ],
        if (unreadable.isNotEmpty) ...[
          ...section(
            'unreadable',
            '${l10n.corruptedTitle} · ${unreadable.length}',
            l10n.corruptedHint,
          ),
          ...unreadable,
        ],
      ],
    );
  }

  /// The message of a repository that only its creator organizes.
  Widget _creatorOnly(BuildContext context, ToSortLibrary library) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: Text(
        l10n.organizeOnlyCreator(_creatorName(library)),
        style: context.type.caption.copyWith(color: context.colors.muted),
      ),
    );
  }

  /// Name of the creator of [library]: its member, else its id.
  static String _creatorName(ToSortLibrary library) {
    final creator = library.library.collab?.createdBy;
    return library.library.members
            .where((m) => m.id == creator)
            .map((m) => m.name)
            .firstOrNull ??
        creator ??
        library.entry.displayName;
  }

  /// "Finish the organization…" of a library being organized by this
  /// member.
  Widget _finishButton(
    BuildContext context,
    ToSortLibrary library,
    String? name,
  ) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: Align(
        alignment: Alignment.centerRight,
        child: FilledButton(
          onPressed: () => _finish(context, library),
          child: Text([l10n.finishOrganization, ?name].join(' · ')),
        ),
      ),
    );
  }

  /// Finishes the organization of [library] once confirmed, then goes back
  /// to the main view; refused with its reason or its report.
  Future<void> _finish(BuildContext context, ToSortLibrary library) async {
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final tasks = ref.read(tasksProvider.notifier);
    final name = library.entry.displayName;
    if (!(await confirm(
          context,
          title: l10n.finishOrganizationTitle(name),
          content: l10n.finishOrganizationBody,
          action: l10n.finishOrganizationAction,
        ) ??
        false)) {
      return;
    }
    try {
      await ref.read(libraryCatalogProvider).finish(library.entry.id);
    } on FinishRefused catch (refused) {
      if (!context.mounted) return;
      switch (refused.problem) {
        case FinishProblem.notCreator:
          tasks.notify(
            l10n.organizeOnlyCreator(_creatorName(library)),
            level: NoticeLevel.error,
          );
        case FinishProblem.fixToUndo:
          tasks.notify(l10n.finishRefusedFixToUndo, level: NoticeLevel.error);
        case FinishProblem.inventoryIncomplete:
          tasks.notify(
            l10n.finishRefusedInventoryIncomplete,
            level: NoticeLevel.error,
          );
        case FinishProblem.inventoryGap:
          await showReport(
            context,
            l10n.finishRefusedInventoryGap,
            refused.report,
            subject: name,
          );
      }
      return;
    } on TaskCancelled {
      return;
    } on Object catch (error) {
      tasks.notify(failureMessage(l10n, error), level: NoticeLevel.error);
      return;
    }
    if (context.mounted) navigator.pop();
  }

  /// "Select all", the counter and "Fix…" over the [shown] cards: the
  /// selected ones, all of them when none is.
  Widget _header(BuildContext context, Map<ToSortCard, _Choices> shown) {
    final l10n = AppLocalizations.of(context);
    final keys = shown.keys.toSet();
    final selected = _selected.intersection(keys);
    final toRun = [
      for (final MapEntry(:key, value: choices) in shown.entries)
        if (selected.isEmpty || selected.contains(key)) (key.$1, choices),
    ];
    final valid = toRun.every((c) => c.$2.isValid);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: Space.m,
          children: [
            Expanded(
              child: CheckRow(
                value: selected.length == keys.length,
                label: l10n.selectAll,
                onChanged: (all) => setState(() {
                  _selected.removeAll(keys);
                  if (all) _selected.addAll(keys);
                }),
              ),
            ),
            Text(
              l10n.selectedCount(selected.length),
              style: context.type.readout,
            ),
            FilledButton(
              onPressed: valid
                  ? () => _run(context, {
                      for (final (library, _) in toRun)
                        library: [
                          for (final (l, choices) in toRun)
                            if (l == library) choices.fix(),
                        ],
                    })
                  : null,
              child: Text(l10n.fixAction),
            ),
          ],
        ),
        if (!valid)
          Text(
            l10n.toSortFixInvalid,
            style: context.type.caption.copyWith(color: context.colors.muted),
          ),
      ],
    );
  }

  /// Name of the root of [library]: the name of the library, with its
  /// root when it has two (#181).
  static String _rootName(AppLocalizations l10n, ToSortLibrary library) {
    final name = library.entry.displayName;
    if (library.entry.repositoryRoot == null) return name;
    return switch (library.source) {
      RootKind.repository => l10n.toSortRepositoryOf(name),
      RootKind.workspace => l10n.toSortWorkspaceOf(name),
    };
  }

  /// An entry with no action: its name, its folder and [detail].
  static Widget _plain(String path, String? library, {String? detail}) {
    final folder = p.posix.dirname(path);
    return Item(
      title: p.posix.basename(path),
      subtitle: [?library, if (folder != '.') folder].join(' · '),
      details: [?detail],
    );
  }

  /// Moves the project of [version] to the title the user chooses, after
  /// the preview.
  Future<void> _moveProject(
    BuildContext context,
    _Choices choices,
    FixVersion version,
  ) async {
    final library = choices.library;
    final target = await askProjectTarget(
      context,
      library: library.library,
      titles: library.scan.titles,
      project: p.posix.basename(version.source),
    );
    if (target == null || !context.mounted) return;
    await _run(context, {
      (library.entry.id, library.source): [
        MoveProject(
          version,
          target,
          level: library.library.layout!.leaf.key,
          parentLevels: parentLevelKeys(library.library.layout!),
          force: choices.force,
          sourceTitle: sourceTitleOf(
            choices.candidate,
            library.library,
            library.scan.nodes,
          ),
        ),
      ],
    });
  }

  /// Previews [fixes], then runs them library by library, once confirmed,
  /// each in the foreground (SPEC §5.2); one without report stops the next.
  Future<void> _run(
    BuildContext context,
    Map<FixRoot, List<MigrationFix>> fixes,
  ) async {
    final l10n = AppLocalizations.of(context);
    final tasks = ref.read(tasksProvider.notifier);
    final actions = ref.read(migrationActionsProvider);
    if (!await confirmFixes(context, fixes)) return;
    try {
      for (final MapEntry(key: (library, source), value: batch)
          in fixes.entries) {
        if (await actions.fix(library, batch, source: source) == null) return;
      }
    } on Object catch (error) {
      tasks.notify(failureMessage(l10n, error), level: NoticeLevel.error);
    }
  }
}

/// The card of the candidate of [choices]: its own changes rebuild it
/// alone, then [onEdited] tells the page.
class _CandidateTile extends StatefulWidget {
  const _CandidateTile({
    super.key,
    required this.choices,
    required this.library,
    required this.selected,
    required this.onSelected,
    required this.onEdited,
    required this.onMove,
  });

  final _Choices choices;

  /// Name of its library, when several are shown.
  final String? library;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final VoidCallback onEdited;
  final ValueChanged<FixVersion> onMove;

  @override
  State<_CandidateTile> createState() => _CandidateTileState();
}

class _CandidateTileState extends State<_CandidateTile> {
  void _update(void Function() change) {
    setState(change);
    widget.onEdited();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final choices = widget.choices;
    final candidate = choices.candidate;
    final fix = choices.fix();
    final root = candidate.root;
    final parent = root.isEmpty ? '' : p.posix.dirname(root);
    // Only the title folder of an organized title moves (not an attach).
    final moves = switch (fix) {
      OrganizeTitle(titleFolder: true) => proposedMoves(candidate),
      _ => const <ReportItem>[],
    };
    final composed =
        moves.any((m) => m.path == root) && moves.any((m) => m.path != root);
    String move(ReportItem m) => l10n.toSortMove(m.path, m.target!);
    return CandidateCard(
      title: root.isEmpty
          ? choices.library.entry.displayName
          : p.posix.basename(root),
      subtitle: [
        ?widget.library,
        if (parent != '.' && parent.isNotEmpty) parent,
      ].join(' · '),
      issues: _issueLines(l10n, candidate),
      fix: switch (fix) {
        AttachVersions(:final target) => l10n.toSortAttach(target),
        _ when fix.target == root => l10n.toSortOrganize,
        _ => l10n.toSortOrganizeAt(fix.target),
      },
      moves: [
        for (final m in moves)
          if (!composed || m.path == root) move(m),
      ],
      ancestorMove: composed
          ? [
              for (final m in moves)
                if (m.path != root) move(m),
            ].join('\n')
          : null,
      moveAncestors: choices.moveAncestors,
      onMoveAncestors: (on) => _update(() => choices.moveAncestors = on),
      selected: widget.selected,
      onSelected: widget.onSelected,
      statuses: choices.statuses,
      sameStatus: choices.sameStatus,
      onSameStatus: (on) => _update(() => choices.sameStatus = on),
      status: choices.status,
      onStatus: (s) => _update(() => choices.status = s),
      force: choices.force,
      onForce: (on) => _update(() => choices.force = on),
      versions: [
        for (final v in fix.versions)
          VersionFields(
            key: ValueKey(v.source),
            project: root.isEmpty
                ? v.source
                : v.source.substring(root.length + 1),
            // As stored: the common status goes only to the move of a project.
            version: choices.stored(v),
            members: choices.library.library.members,
            statuses: choices.sameStatus ? null : choices.statuses,
            onChanged: (changed) =>
                _update(() => choices.versions[changed.source] = changed),
            onMove: () => widget.onMove(v),
          ),
      ],
    );
  }
}

/// The issue lines of the card of [candidate]: one per kind with its count,
/// each leftover listed under its kind with its size (#304), relative to
/// the candidate folder.
List<String> _issueLines(AppLocalizations l10n, ScanCandidate candidate) => [
  for (final (kind, items) in candidate.issues.sections) ...[
    '${reportKindLabel(l10n, kind)} · ${items.length}',
    if (kind == ReportKind.leftover)
      for (final item in items)
        '  ${item.path.substring(candidate.root.length + 1)} · '
            '${reportDetail(kind, item.detail ?? '')}',
  ],
];

/// Heights of the entries of the page from the theme tokens: their extent
/// until they are laid out ([MeasuredList]).
final class _Sizes {
  _Sizes(BuildContext context) {
    final type = context.type;
    double line(TextStyle style) => lineHeight(context, style);
    caption = line(type.caption);
    legend = line(context.legend);
    _body = line(type.body);
    _title = line(type.item);
    _readout = line(type.readoutSmall);
    _detail = line(type.caption.copyWith(height: Leading.loose));
  }

  late final double caption;
  late final double legend;
  late final double _body;
  late final double _title;
  late final double _readout;
  late final double _detail;

  /// A [CheckRow]: its light or its label, padded.
  double get _check => Space.xs * 2 + max(IconSize.ledL, _body);

  /// An [Item] with a subtitle when [subtitle], [details] lines and a
  /// [body] of that height.
  double _item({required bool subtitle, int details = 0, double? body}) =>
      Space.sm +
      Sizes.hairline * 2 +
      Space.md * 2 +
      _title +
      (subtitle ? Space.xxs + _readout : 0) +
      (details > 0 ? Space.sm + details * _detail : 0) +
      (body == null ? 0 : body + Space.md);

  /// An entry with no action ([_ToSortListState._plain]).
  double plain(String path, {String? library, bool detail = false}) => _item(
    subtitle: library != null || p.posix.dirname(path) != '.',
    details: detail ? 1 : 0,
  );

  /// A file outside any title ([OutsideFile]).
  double outside(String path, {String? library}) => _item(
    subtitle: library != null || p.posix.dirname(path) != '.',
    body: Sizes.field,
  );

  /// The card of [choices] ([_CandidateTile]): its issues, its fix, its
  /// moves, its versions and the status row.
  double card(_Choices choices, {String? library}) {
    final candidate = choices.candidate;
    final root = candidate.root;
    final parent = root.isEmpty ? '' : p.posix.dirname(root);
    final proposed = choices._proposed();
    final moves = switch (proposed) {
      OrganizeTitle(titleFolder: true) => proposedMoves(candidate),
      _ => const <ReportItem>[],
    };
    final composed =
        moves.any((m) => m.path == root) && moves.any((m) => m.path != root);
    final moveLines = composed
        ? moves.where((m) => m.path == root).length
        : moves.length;
    // The project line, the fields, then the folder and its switch.
    final version =
        Space.s +
        max(_readout, IconAction.size) +
        Space.xs +
        Sizes.field +
        Space.s +
        max(Sizes.field, Space.s + IconSize.ledL + Space.xs * 2);
    final status = max(
      max(_check, choices.sameStatus ? Sizes.field : 0.0),
      IconSize.ledL + Space.xs * 2,
    );
    return _item(
      subtitle: library != null || (parent != '.' && parent.isNotEmpty),
      // One line per kind, and one per leftover ([_issueLines]).
      details:
          candidate.issues.sections.length +
          (candidate.issues.items[ReportKind.leftover]?.length ?? 0),
      body:
          _body +
          moveLines * caption +
          (composed ? _check : 0) +
          proposed.versions.length * version +
          Space.s +
          status,
    );
  }
}
