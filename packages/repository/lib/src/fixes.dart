import 'package:reaharvest_domain/reaharvest_domain.dart';

import 'library_path.dart';
import 'media.dart';
import 'media_plan.dart';
import 'migration.dart';

/// One version of a migration fix (SPEC §5.8 step 4): its project and what
/// it becomes. Plain data, sendable to an isolate.
final class FixVersion {
  const FixVersion(
    this.source, {
    required this.folder,
    required this.label,
    this.owner,
    this.ownerName,
    this.status,
    this.ownerFolder,
    this.statusFolder,
  });

  /// Library path of its project.
  final String source;

  /// Name of its version folder in the target title (its file keeps its
  /// name); on a clash `<folder> - <ownerName>` when it has an owner, then
  /// a free `name (n)` variant (SPEC §5.8 step 4).
  final String folder;

  /// Its label (SPEC §4.2).
  final String label;

  /// Its owner; null when the library declares no members.
  final MemberId? owner;

  /// Name of [owner], used to name its folder on a clash; null without
  /// owner.
  final String? ownerName;

  /// Its status, if any (SPEC §5.9).
  final String? status;

  /// Library path of the folder whose name gave [owner], said in the
  /// report; null when [owner] comes from elsewhere.
  final String? ownerFolder;

  /// Library path of the folder whose name gave [status], said in the
  /// report; null when [status] comes from elsewhere.
  final String? statusFolder;

  /// This version with the folder, label, owner and status chosen by the
  /// user (SPEC §5.8 step 4); its source kept, and the folder that gave its
  /// owner or status while that value is kept.
  FixVersion withChoices({
    required String folder,
    required String label,
    MemberId? owner,
    String? ownerName,
    String? status,
  }) => FixVersion(
    source,
    folder: folder,
    label: label,
    owner: owner,
    // The name of the owner kept while the owner is: never another's.
    ownerName: owner == null
        ? null
        : ownerName ?? (owner == this.owner ? this.ownerName : null),
    status: status,
    ownerFolder: owner == this.owner ? ownerFolder : null,
    statusFolder: status == this.status ? statusFolder : null,
  );

  @override
  String toString() =>
      ['$source -> $folder', label, ?owner, ?status].join(', ');
}

/// A migration fix of a title candidate (SPEC §5.8 step 4, #148). Plain
/// data, sendable to an isolate.
sealed class MigrationFix {
  const MigrationFix(
    this.path,
    this.target,
    this.versions, {
    required this.level,
    this.force = false,
    this.parentLevels = const [],
    this.sourceTitle,
  });

  /// Library path of the candidate root, or of the project moved.
  final String path;

  /// For a fix moving projects out of a title folder ([AttachVersions],
  /// [MoveProject]): that title folder, cleaned of its leftovers once they
  /// are moved (SPEC §5.8 step 4, #304); null when the source is no title
  /// folder.
  final String? sourceTitle;

  /// Path of the target title.
  final String target;

  /// Its versions, organized in this order.
  final List<FixVersion> versions;

  /// Layout key of the title level, for the node file of a title the fix
  /// creates.
  final String level;

  /// Layout keys of the levels above the title, the top one first: the
  /// node file of each folder above the target that has none is created
  /// with its key (the scan of a repository writes none, SPEC §3.2, #181).
  final List<String> parentLevels;

  /// Whether its versions with a missing or external media (e.g. one of
  /// another computer, that REAPER will ask for when the project opens)
  /// are organized too, rather than left as they are.
  final bool force;

  /// Name of the fix in the migration journal.
  String get kind;

  /// This fix with the [versions] and [force] chosen by the user.
  MigrationFix withChoices({
    required List<FixVersion> versions,
    required bool force,
  });

  @override
  String toString() => [
    '$kind $path -> $target${force ? ', forced' : ''}',
    for (final v in versions) '  $v',
  ].join('\n');
}

/// Organizes the candidate [path] into version folders at [target]: a
/// title folder ([titleFolder]) is moved there first; the projects of a
/// candidate placed above the title level move one by one into the target
/// title, created.
final class OrganizeTitle extends MigrationFix {
  const OrganizeTitle(
    super.path,
    super.target,
    super.versions, {
    required super.level,
    super.force,
    super.parentLevels,
    this.titleFolder = true,
  });

  /// Whether [path] is a title folder, moved as a whole.
  final bool titleFolder;

  @override
  String get kind => 'organizeTitle';

  @override
  OrganizeTitle withChoices({
    required List<FixVersion> versions,
    required bool force,
  }) => OrganizeTitle(
    path,
    target,
    versions,
    level: level,
    force: force,
    parentLevels: parentLevels,
    titleFolder: titleFolder,
  );
}

/// Attaches the versions of the candidate [path] to the existing title
/// [target]: their version folders join it, their node entries are added.
final class AttachVersions extends MigrationFix {
  const AttachVersions(
    super.path,
    super.target,
    super.versions, {
    required super.level,
    super.force,
    super.parentLevels,
    super.sourceTitle,
  });

  @override
  String get kind => 'attachVersions';

  @override
  AttachVersions withChoices({
    required List<FixVersion> versions,
    required bool force,
  }) => AttachVersions(
    path,
    target,
    versions,
    level: level,
    force: force,
    parentLevels: parentLevels,
    sourceTitle: sourceTitle,
  );
}

/// Moves one project to another title [target] (created if missing), where
/// it becomes a version folder.
final class MoveProject extends MigrationFix {
  MoveProject(
    FixVersion version,
    String target, {
    required super.level,
    super.force,
    super.parentLevels,
    super.sourceTitle,
  }) : super(version.source, target, [version]);

  @override
  String get kind => 'moveProject';

  /// The single version of [versions] replaces its own.
  @override
  MoveProject withChoices({
    required List<FixVersion> versions,
    required bool force,
  }) => MoveProject(
    versions.single,
    target,
    level: level,
    force: force,
    parentLevels: parentLevels,
    sourceTitle: sourceTitle,
  );
}

/// Moves the file [path], found outside any title (an orphan node file, a
/// document beside the titles), into the `Unsorted/` folder of the
/// existing title [target], under a free `name (n)` variant of its name
/// (SPEC §5.8 step 4). Nothing else is changed: no version, no title
/// created.
final class AttachFile extends MigrationFix {
  const AttachFile(String path, String target)
    : super(path, target, const [], level: '');

  @override
  String get kind => 'attachFile';

  /// Nothing to choose but its title: the same fix.
  @override
  AttachFile withChoices({
    required List<FixVersion> versions,
    required bool force,
  }) => this;
}

/// Brings the media of one adopted version, already in its own version
/// folder, into its `Media/` (SPEC §5.8 step 4, #84): [path] is the version
/// folder, [target] the title folder, and the single version holds the
/// project. Only the media move or are copied, and the references and the
/// record path are rewritten: no title, label, owner, status, id, rename or
/// `Assets/` change.
final class OrganizeVersionMedia extends MigrationFix {
  OrganizeVersionMedia(FixVersion version)
    // The title lies above the `Versions/` of the version folder.
    : super(
        parentOf(version.source),
        parentOf(parentOf(parentOf(version.source))),
        [version],
        level: '',
      );

  @override
  String get kind => 'organizeVersionMedia';

  /// Nothing to choose: the same fix.
  @override
  OrganizeVersionMedia withChoices({
    required List<FixVersion> versions,
    required bool force,
  }) => this;
}

/// Applies [fixes] through the storage of [migration] (so that no file is
/// lost), one by one, each between a `fixStart` and a `fixEnd` line of its
/// journal (`ok:false` when it throws): a failed fix is reported and the
/// others go on. Each fix is gathered, planned ([planFix]) and applied
/// ([applyPlan]); [usage] tells the projects referencing each media of the
/// library ([mediaUsage]). A fix with nothing to do but a failure (a
/// project that cannot be read) fails. [onProgress] receives the
/// operations done of each fix ([applyPlan]).
Future<Report> applyFixes(
  Migration migration,
  List<MigrationFix> fixes, {
  Map<String, List<String>> usage = const {},
  void Function(int done, int total)? onProgress,
}) async {
  final storage = migration.storage;
  final journal = migration.journal;
  var report = const Report();
  for (final fix in fixes) {
    final number = await journal.startFix(fix.kind, fix.path);
    try {
      final plan = planFix(fix, await gatherFix(storage, fix), usage: usage);
      if (plan.operations.isEmpty) {
        if (plan.blocked.items[ReportKind.fixFailed] case [final failed, ...]) {
          throw StateError(failed.detail ?? failed.path);
        }
      }
      report += await applyPlan(storage, plan, onProgress: onProgress);
    } on Object catch (error) {
      await journal.endFix(number, ok: false);
      report += Report.grouped([
        ReportTitleGroup(
          fix.target,
          Report({
            ReportKind.fixFailed: [ReportItem(fix.path, '$error')],
          }),
        ),
      ]);
      continue;
    }
    await journal.endFix(number, ok: true);
  }
  return report;
}
