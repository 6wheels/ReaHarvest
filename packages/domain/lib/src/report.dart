import 'library.dart';

/// Level of a report section, in display order.
enum ReportLevel { error, warning, skipped, done }

/// Kind of outcome of a long action, with its level (SPEC §5.2). Declared
/// grouped by level, in [ReportLevel] order: this is the display order.
enum ReportKind {
  scanFailed(ReportLevel.error),
  corrupted(ReportLevel.error),
  fileLost(ReportLevel.error),
  fixFailed(ReportLevel.error),
  undoFailed(ReportLevel.error),
  undoCopyUnusable(ReportLevel.error),
  titleTooHigh(ReportLevel.warning),
  misplacedLevel(ReportLevel.warning),
  unknownValue(ReportLevel.warning),
  outsideLayout(ReportLevel.warning),
  projectTooShallow(ReportLevel.warning),
  knownVersionElsewhere(ReportLevel.warning),
  projectInTitleFolder(ReportLevel.warning),
  severalProjectsInVersion(ReportLevel.warning),
  duplicateVersionId(ReportLevel.warning),
  projectCopy(ReportLevel.warning),
  orphanNode(ReportLevel.warning),
  fileOutsideTitle(ReportLevel.warning),
  mediaOutsideVersion(ReportLevel.warning),
  missingMedia(ReportLevel.warning),
  externalMedia(ReportLevel.warning),
  recordPathNotMedia(ReportLevel.warning),
  renderFileForm(ReportLevel.warning),
  referencedByPlugin(ReportLevel.warning),
  otherFile(ReportLevel.warning),
  leftover(ReportLevel.warning),
  referencedByProject(ReportLevel.warning),
  projectUnreadable(ReportLevel.warning),
  libraryUnavailable(ReportLevel.skipped),
  targetExists(ReportLevel.skipped),
  folderKept(ReportLevel.skipped),
  leftoversKept(ReportLevel.skipped),
  folderMoved(ReportLevel.done),
  fileRenamed(ReportLevel.done),
  fileUnsorted(ReportLevel.done),
  leftoverUnsorted(ReportLevel.done),
  folderRemoved(ReportLevel.done),
  fileMovedToAssets(ReportLevel.done),
  projectMoved(ReportLevel.done),
  backupMoved(ReportLevel.done),
  mediaMoved(ReportLevel.done),
  mediaCopied(ReportLevel.done),
  mediaNormalized(ReportLevel.done),
  ownerFromFolder(ReportLevel.done),
  statusFromFolder(ReportLevel.done),
  fixUndone(ReportLevel.done);

  const ReportKind(this.level);

  final ReportLevel level;
}

/// One reported file or folder, with an optional detail (an error message),
/// and for a misplaced folder, the layout level it was expected at and the
/// proposed target path (SPEC §5.8).
final class ReportItem {
  const ReportItem(this.path, [this.detail]) : level = null, target = null;

  /// Folder found where [level] was expected, to move to [target] if known.
  const ReportItem.misplaced(this.path, {required this.level, this.target})
    : detail = null;

  final String path;
  final String? detail;
  final LayoutLevel? level;
  final String? target;

  /// This item at [path].
  ReportItem withPath(String path) => level == null
      ? ReportItem(path, detail)
      : ReportItem.misplaced(path, level: level, target: target);

  @override
  bool operator ==(Object other) =>
      other is ReportItem &&
      other.path == path &&
      other.detail == detail &&
      other.level?.key == level?.key &&
      other.target == target;

  @override
  int get hashCode => Object.hash(path, detail, level?.key, target);

  @override
  String toString() => [
    path,
    if (detail != null) ': $detail',
    if (level != null) ' [${level!.key}]',
    if (target != null) ' -> $target',
  ].join();
}

/// What a fix report says of one version of a title: the header of its
/// group (its project [source], [label], [owner] name, [status] and the
/// [folder] it ends in; null when it is left as it is), and its lines.
final class ReportVersionGroup {
  const ReportVersionGroup(
    this.source,
    this.label, {
    this.owner,
    this.status,
    this.folder,
    this.report = const Report(),
  });

  final String source;
  final String label;
  final String? owner;
  final String? status;
  final String? folder;

  /// Lines of this version, without groups.
  final Report report;

  ReportVersionGroup _with(Report report, {String Function(String)? path}) =>
      ReportVersionGroup(
        source,
        label,
        owner: owner,
        status: status,
        folder: folder == null || path == null ? folder : path(folder!),
        report: report,
      );
}

/// What a fix report says of one title: its [title] path, the lines that
/// belong to no version, then one group per version.
final class ReportTitleGroup {
  const ReportTitleGroup(this.title, this.report, [this.versions = const []]);

  final String title;

  /// Lines of the title that belong to no version, without groups.
  final Report report;
  final List<ReportVersionGroup> versions;
}

/// Report of a long action (SPEC §5.2): items by kind of outcome, the ones
/// of a fix grouped by title, then by version ([groups]); the other lines
/// are [ungrouped].
final class Report {
  const Report([this.ungrouped = const {}, this.groups = const []]);

  /// A report made of [groups] only.
  const Report.grouped(List<ReportTitleGroup> groups) : this(const {}, groups);

  final Map<ReportKind, List<ReportItem>> ungrouped;
  final List<ReportTitleGroup> groups;

  /// Every line, grouped or not, by kind.
  Map<ReportKind, List<ReportItem>> get items {
    if (groups.isEmpty) return ungrouped;
    final all = <ReportKind, List<ReportItem>>{};
    void add(Map<ReportKind, List<ReportItem>> lines) {
      for (final MapEntry(:key, :value) in lines.entries) {
        (all[key] ??= []).addAll(value);
      }
    }

    add(ungrouped);
    for (final group in groups) {
      add(group.report.ungrouped);
      for (final version in group.versions) {
        add(version.report.ungrouped);
      }
    }
    return all;
  }

  /// This report with each line through [item], and each path of a group
  /// header (title, version folder) through [path] if given. Groups are
  /// kept.
  Report map(
    ReportItem Function(ReportKind kind, ReportItem item) item, {
    String Function(String)? path,
  }) {
    Report lines(Report report) => Report({
      for (final MapEntry(key: kind, value: list) in report.ungrouped.entries)
        kind: [for (final i in list) item(kind, i)],
    });
    return Report(lines(this).ungrouped, [
      for (final group in groups)
        ReportTitleGroup(
          path == null ? group.title : path(group.title),
          lines(group.report),
          [
            for (final v in group.versions)
              v._with(lines(v.report), path: path),
          ],
        ),
    ]);
  }

  /// Non-empty sections, in [ReportKind] order (by level).
  List<(ReportKind, List<ReportItem>)> get sections {
    final all = items;
    return [
      for (final kind in ReportKind.values)
        if (all[kind] case final list? when list.isNotEmpty) (kind, list),
    ];
  }

  bool get isEmpty => sections.isEmpty;

  bool get hasErrors => _has(ReportLevel.error);

  bool get hasWarnings => _has(ReportLevel.warning);

  bool _has(ReportLevel level) =>
      sections.any((section) => section.$1.level == level);

  /// Items of both reports; the groups of the same title (and, in it, of
  /// the same version) are merged.
  Report operator +(Report other) => Report(
    {
      for (final kind in {...ungrouped.keys, ...other.ungrouped.keys})
        kind: [...?ungrouped[kind], ...?other.ungrouped[kind]],
    },
    groups.isEmpty && other.groups.isEmpty
        ? const []
        : _mergeGroups([...groups, ...other.groups]),
  );

  static List<ReportTitleGroup> _mergeGroups(List<ReportTitleGroup> all) {
    final titles = <String, ReportTitleGroup>{};
    for (final group in all) {
      final known = titles[group.title];
      if (known == null) {
        titles[group.title] = group;
        continue;
      }
      final versions = <String, ReportVersionGroup>{
        for (final v in known.versions) v.source: v,
      };
      for (final v in group.versions) {
        final same = versions[v.source];
        versions[v.source] = same == null
            ? v
            : same._with(same.report + v.report);
      }
      titles[group.title] = ReportTitleGroup(
        group.title,
        known.report + group.report,
        versions.values.toList(),
      );
    }
    return titles.values.toList();
  }

  /// Plain text, one section per line block (for the log).
  @override
  String toString() => [
    for (final (kind, list) in sections) ...[
      '${kind.name} (${list.length})',
      for (final item in list) '  $item',
    ],
  ].join('\n');

  /// Like [toString], with at most [perKind] items of each kind, then
  /// `  … N more` when items were left out (for the log of a scan).
  String summary({int perKind = 10}) => [
    for (final (kind, list) in sections) ...[
      '${kind.name} (${list.length})',
      for (final item in list.take(perKind)) '  $item',
      if (list.length > perKind) '  … ${list.length - perKind} more',
    ],
  ].join('\n');
}
