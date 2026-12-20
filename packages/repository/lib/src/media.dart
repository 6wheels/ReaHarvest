import 'dart:async';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_rpp/reaharvest_rpp.dart';

import 'conventions.dart';
import 'fixes.dart';
import 'guarded_storage.dart';
import 'library_path.dart';
import 'media_plan.dart';
import 'mounted_folder_storage.dart';
import 'node_file.dart';
import 'plugin_names.dart';
import 'progress_throttle.dart';
import 'project_file.dart';
import 'scaffold.dart';
import 'scanner.dart' show ScanResult;

/// Projects referencing each media of the library, by file path, from the
/// versions of the titles and of the title candidates of [result]. Projects
/// outside them are not indexed, hence not listed.
Map<String, List<String>> mediaUsage(ScanResult result) {
  final usage = <String, Set<String>>{};
  void add(String project, List<String> refs) {
    for (final ref in refs) {
      if (resolveReference(parentOf(project), ref) case final file?) {
        usage.putIfAbsent(file, () => {}).add(project);
      }
    }
  }

  for (final title in result.titles) {
    for (final v in title.versions) {
      add(joinPath(title.path, v.fileName), v.media);
    }
  }
  for (final candidate in result.candidates) {
    for (final v in candidate.versions) {
      add(joinPath(candidate.root, v.fileName), v.media);
    }
  }
  return {
    for (final MapEntry(:key, :value) in usage.entries) key: [...value],
  };
}

/// Gathers the facts of [fix] for [planFix], by reads only: the listing of
/// its folder (the candidate root, or the folder of the project moved, its
/// source title when it has one;
/// recursive unless it is the library root or a candidate placed above the
/// title level); the facts of its projects and of the subprojects they
/// reference, each read once, one at a time, its text not kept (gathering
/// stops at the first unreadable or missing one, recorded); the entries of
/// the files they reference and of the proxy files of the subprojects; the
/// target folder and the names it holds; the folders above it without
/// node file ([MigrationFix.parentLevels]). For an [AttachFile]: the entry
/// of its file, the target folder, the names it holds and those of its
/// `Unsorted/` folder.
///
/// [onProgress] receives, after each project read (not for an
/// [AttachFile]), the count of projects read of the projects known so far:
/// the projects of the versions, and the subprojects found since.
Future<FixFacts> gatherFix(
  RepositoryStorage storage,
  MigrationFix fix, {
  void Function(int done, int total)? onProgress,
}) async {
  if (fix is AttachFile) return _gatherAttach(storage, fix);
  final facts = await _gatherProjects(storage, fix, onProgress);
  return facts.withTitles(await _titlesWithUnsorted(storage, fix, facts));
}

/// Lowercase paths of the titles (nodes of the level of [fix]) holding an
/// `Unsorted` folder on the way to a file of [facts]: `Unsorted` is
/// reserved only in a title, wherever it is placed.
Future<Set<String>> _titlesWithUnsorted(
  RepositoryStorage storage,
  MigrationFix fix,
  FixFacts facts,
) async {
  final candidates = <String>{};
  for (final path in [...facts.files.keys, ...facts.projects.keys]) {
    final segments = parentOf(path).split('/');
    for (var i = 0; i < segments.length; i++) {
      if (segments[i].toLowerCase() == unsortedFolderName.toLowerCase()) {
        candidates.add(segments.take(i).join('/'));
      }
    }
  }
  final titles = <String>{};
  for (final dir in candidates) {
    try {
      if ((await readNodeFile(storage, dir))?.level == fix.level) {
        titles.add(dir.toLowerCase());
      }
    } on Object catch (error) {
      if (!isReadFailure(error)) rethrow;
    }
  }
  return titles;
}

/// The facts of the projects of [fix] ([gatherFix]).
Future<FixFacts> _gatherProjects(
  RepositoryStorage storage,
  MigrationFix fix,
  void Function(int done, int total)? onProgress,
) async {
  final root = fix is MoveProject ? parentOf(fix.path) : fix.path;
  final shallow = fix is OrganizeTitle && !fix.titleFolder;
  // The title a project moves out of, to clean it after (#304).
  final listed = fix is MoveProject ? fix.sourceTitle ?? root : root;
  final entries = await storage.list(
    listed,
    recursive: listed.isNotEmpty && !shallow,
  );
  // Names a plugin state may hold: the media of the folder, and the other
  // files of a title folder (they go to its `Assets/`).
  final others = fix is OrganizeTitle && fix.titleFolder;
  // The title folder the fix cleans of its leftovers (#304): every file of
  // it may be named, and its other projects are read too.
  final cleaned = fix is OrganizeTitle
      ? (fix.titleFolder ? fix.path : null)
      : fix.sourceTitle;
  final mediaNames = {
    for (final e in entries)
      if (!e.isDirectory &&
          (isMediaFile(e.path) ||
              (others && isOtherFile(root, e.path)) ||
              (cleaned != null && !isProjectFile(e.path))))
        p.posix.basename(e.path),
  };
  final projects = <String, ProjectFacts>{};
  final unreadable = <String, String>{};
  final files = <String, StorageEntry>{};
  final target = await storage.stat(fix.target);
  // Another title: its projects are read for their ids (not for the media
  // of one version: its title is the same, nothing else is read).
  final readIds =
      fix.target.toLowerCase() != root.toLowerCase() &&
      fix is! OrganizeVersionMedia;
  final targetEntries = target != null && target.isDirectory
      ? await storage.list(fix.target, recursive: readIds)
      : const <StorageEntry>[];
  final targetNames = {
    for (final e in targetEntries)
      if (parentOf(e.path) == fix.target)
        p.posix.basename(e.path).toLowerCase(),
  };
  final targetVersions = [
    for (final e in targetEntries)
      if (e.isDirectory &&
          parentOf(e.path) == fix.target &&
          isVersionsFolder(p.posix.basename(e.path)))
        e.path,
  ].firstOrNull;
  final targetVersionNames = {
    if (targetVersions != null)
      for (final e
          in readIds ? targetEntries : await storage.list(targetVersions))
        if (parentOf(e.path) == targetVersions)
          p.posix.basename(e.path).toLowerCase(),
  };
  final targetIds = <VersionId>{};
  final sources = {for (final v in fix.versions) v.source.toLowerCase()};
  if (readIds) {
    for (final e in targetEntries) {
      final rest = relativeTo(fix.target, e.path).split('/')..removeLast();
      if (e.isDirectory ||
          !isProjectFile(e.path) ||
          sources.contains(e.path.toLowerCase()) ||
          rest.any((s) => isExcludedFolder(s) || isSetAsideFolder(s))) {
        continue;
      }
      try {
        final (:text, encoding: _) = await readProject(storage, e.path);
        final project = RppProject.parse(text);
        final id = VersionMetadata.fromExtState(
          project.extState(VersionMetadata.section),
        )?.id;
        if (id != null) targetIds.add(id);
      } on FormatException {
        // Unreadable: no id to keep.
      }
    }
  }
  final otherProjects = <String, ProjectFacts>{};
  final othersUnreadable = <String, String>{};
  final missingParents = <String, String>{};
  final segments = fix.target.split('/');
  for (final (i, level) in fix.parentLevels.indexed) {
    if (i + 1 >= segments.length) break;
    final dir = segments.take(i + 1).join('/');
    if (await storage.stat(joinPath(dir, nodeFileName)) == null) {
      missingParents[dir] = level;
    }
  }
  FixFacts facts() => FixFacts(
    entries: entries,
    projects: projects,
    unreadable: unreadable,
    files: files,
    target: target,
    targetNames: targetNames,
    targetVersions: targetVersions,
    targetVersionNames: targetVersionNames,
    targetIds: targetIds,
    missingParents: missingParents,
    others: otherProjects,
    othersUnreadable: othersUnreadable,
  );

  // Projects read, and known: those of the versions, then the subprojects
  // found.
  var read = 0;
  var known = fix.versions.length;
  Future<bool> gather(String path) async {
    try {
      projects[path] = await _readFacts(storage, path, mediaNames);
      return true;
    } on FormatException catch (error) {
      unreadable[path] = error.message;
      return false;
    } finally {
      onProgress?.call(++read, known);
    }
  }

  for (final v in fix.versions) {
    if (!await gather(v.source)) return facts();
  }
  for (final v in fix.versions) {
    for (final ref in projects[v.source]!.references) {
      final file = resolveReference(parentOf(v.source), ref);
      if (file == null || files.containsKey(file)) continue;
      final found = await storage.stat(file);
      if (found == null) continue;
      files[file] = found;
      if (found.isDirectory || !isProjectFile(file)) continue;
      final proxy = '$file$proxySuffix';
      if (await storage.stat(proxy) case final entry?) files[proxy] = entry;
      if (projects.containsKey(file)) continue;
      known++;
      if (!await gather(file)) return facts();
    }
  }
  if (cleaned != null) {
    // The other projects of the title: what they use is not a leftover.
    final rest = [
      for (final e in entries)
        if (!e.isDirectory &&
            isProjectFile(e.path) &&
            isWithin(e.path, cleaned) &&
            !sources.contains(e.path.toLowerCase()) &&
            !projects.containsKey(e.path) &&
            !relativeTo(
              cleaned,
              e.path,
            ).split('/').any((s) => isSetAsideFolder(s) || isExcludedFolder(s)))
          e.path,
    ];
    known += rest.length;
    for (final path in rest) {
      try {
        otherProjects[path] = await _readFacts(storage, path, mediaNames);
      } on Object catch (error) {
        // Any read failure (a locked file too) stops the cleaning only.
        if (!isReadFailure(error)) rethrow;
        othersUnreadable[path] = error is FormatException
            ? error.message
            : '$error';
      } finally {
        onProgress?.call(++read, known);
      }
    }
  }
  return facts();
}

/// The facts of [fix] ([gatherFix]).
Future<FixFacts> _gatherAttach(
  RepositoryStorage storage,
  AttachFile fix,
) async {
  final source = await storage.stat(fix.path);
  final target = await storage.stat(fix.target);
  final targetEntries = target != null && target.isDirectory
      ? await storage.list(fix.target)
      : const <StorageEntry>[];
  final unsorted = targetEntries
      .where(
        (e) =>
            e.isDirectory &&
            p.posix.basename(e.path).toLowerCase() ==
                unsortedFolderName.toLowerCase(),
      )
      .firstOrNull;
  // The projects beside the file may name it (a plugin state, SPEC §4.3).
  final named = <String, ProjectFacts>{};
  final unreadable = <String, String>{};
  if (source != null && !source.isDirectory) {
    final name = p.posix.basename(fix.path);
    // The projects of the folder, and of its parents up to the library
    // root: an unreadable one may use the file (its recordings lie in a
    // subfolder).
    for (var dir = parentOf(fix.path); ; dir = parentOf(dir)) {
      for (final e in await storage.list(dir)) {
        if (e.isDirectory || !isProjectFile(e.path)) continue;
        try {
          final facts = await _readFacts(storage, e.path, [name]);
          if (dir == parentOf(fix.path)) named[e.path] = facts;
        } on Object catch (error) {
          // Any read failure (a locked file too) blocks the attachment.
          if (!isReadFailure(error)) rethrow;
          unreadable[e.path] = error is FormatException
              ? error.message
              : '$error';
        }
      }
      if (dir.isEmpty) break;
    }
  }
  return FixFacts(
    entries: [?source],
    projects: named,
    unreadable: unreadable,
    target: target,
    targetNames: {
      for (final e in targetEntries) p.posix.basename(e.path).toLowerCase(),
    },
    unsortedFolder: unsorted?.path,
    unsortedNames: {
      if (unsorted != null)
        for (final e in await storage.list(unsorted.path))
          p.posix.basename(e.path).toLowerCase(),
    },
  );
}

/// Facts of the project [path], with which of [names] it names outside its
/// `FILE` lines. Throws [FormatException] if it is missing or cannot be
/// read.
Future<ProjectFacts> _readFacts(
  RepositoryStorage storage,
  String path,
  Iterable<String> names,
) async {
  if (await storage.stat(path) == null) {
    throw FormatException('Project not found: $path');
  }
  final (:text, encoding: _) = await readProject(storage, path);
  final project = RppProject.parse(text);
  return ProjectFacts(
    project.mediaFiles,
    recordPath: project.document.root.line('RECORD_PATH')?.params,
    renderFile: project.renderFile,
    renderPattern: project.renderPattern,
    namedFiles: namedOutsideSources(text, names),
    versionId: VersionMetadata.fromExtState(
      project.extState(VersionMetadata.section),
    )?.id,
  );
}

/// Applies the operations of [plan] in order through [storage] (the
/// guarded storage of a migration, which journals each change before it
/// is made): each project is read, patched and written one at a time.
/// Returns the report: what [plan] leaves intact or reports, then what was
/// done. Stops at the first error, which it throws: the changes made so
/// far stay (their undo is the migration's). [onProgress] receives the
/// count of operations done of the operations planned, after each one.
Future<Report> applyPlan(
  RepositoryStorage storage,
  MediaPlan plan, {
  void Function(int done, int total)? onProgress,
}) async {
  final items = <ReportKind, List<ReportItem>>{};
  final byVersion = <String, Map<ReportKind, List<ReportItem>>>{};
  // Under its version when the plan is grouped, else with the others.
  void add(ReportKind kind, ReportItem item, [String? version]) =>
      (version == null ? items : byVersion.putIfAbsent(version, () => {}))
          .putIfAbsent(kind, () => [])
          .add(item);
  for (final (i, op) in plan.operations.indexed) {
    switch (op) {
      case MoveFile(:final from, :final to, :final role, :final version):
        await storage.move(from, to);
        switch (role) {
          case FileRole.media:
            add(ReportKind.mediaMoved, ReportItem(to, from), version);
          case FileRole.project:
            add(ReportKind.projectMoved, ReportItem(to, from), version);
          case FileRole.folder:
            add(ReportKind.folderMoved, ReportItem(to, from), version);
          case FileRole.unsorted:
            add(ReportKind.fileUnsorted, ReportItem(to, from), version);
          case FileRole.asset:
            add(ReportKind.fileMovedToAssets, ReportItem(to, from), version);
          case FileRole.backup:
            add(ReportKind.backupMoved, ReportItem(to, from), version);
          case FileRole.leftover:
            add(ReportKind.leftoverUnsorted, ReportItem(to, from), version);
          case FileRole.proxy:
            break;
        }
      case RemoveFolder(:final path):
        // Already gone: nothing removed, nothing to report.
        if (await storage.stat(path) == null) break;
        try {
          await storage.deleteEmptyDirectory(path);
          add(ReportKind.folderRemoved, ReportItem(path));
        } on FolderKept catch (kept) {
          // Not empty any more: left in place, the fix goes on.
          add(ReportKind.folderKept, ReportItem(path, kept.reason));
        }
      case CopyFile(:final from, :final to, :final role, :final version):
        await copyKeepingProjectDate(storage, from, to);
        if (role == FileRole.media) {
          add(ReportKind.mediaCopied, ReportItem(to, from), version);
        }
      case CreateFolder(:final path):
        await storage.createDirectory(path);
      case CreateTitle(:final dir, :final level):
        await scaffoldTitle(storage, dir, level);
      case CreateNode(:final dir, :final level):
        await writeNodeFile(storage, dir, NodeFile(NodeId.generate(), level));
      case SetVersionEntries(:final titleDir, :final id, :final status):
        await updateNodeFile(storage, titleDir, (node) {
          final updated = node.withVersion(
            VersionMetadata(id: id, label: op.label, owner: op.owner),
          );
          return status == null
              ? updated
              : updated.withVersionStatus(id, status);
        });
      case RewriteProject(:final path, :final reported, :final version):
        if (await _rewrite(storage, op) && reported) {
          add(ReportKind.mediaNormalized, ReportItem(path), version);
        }
    }
    onProgress?.call(i + 1, plan.operations.length);
  }
  return plan.blocked + _done(plan.blocked, items, byVersion);
}

/// Makes [op]; returns whether the project changed.
Future<bool> _rewrite(RepositoryStorage storage, RewriteProject op) async {
  final (:text, :encoding) = await readProject(storage, op.path);
  var patched = rewriteMediaPaths(text, (ref) => op.references[ref] ?? ref);
  if (op.recordPath case final record?) {
    patched = setRootAttribute(patched, 'RECORD_PATH', record);
  }
  if (op.renderFile case final render?) {
    patched = setRootAttribute(patched, 'RENDER_FILE', render);
  }
  if (op.renderPattern case final pattern?) {
    patched = setRootAttribute(patched, 'RENDER_PATTERN', pattern);
  }
  if (op.versionId case final id?) {
    patched = setExtState(
      patched,
      VersionMetadata.section,
      VersionMetadata(id: id).toExtState(),
    );
  }
  if (patched == text) return false;
  await writeProject(storage, op.path, patched, encoding);
  return true;
}

/// Plans of fixes being computed ([planFixesOn]): the [plans], by path of
/// fix, and [cancel], which stops the computation: [plans] fails at once
/// with [PreviewCancelled], and the future [cancel] returns completes once
/// the isolate has closed its files and ended.
typedef PlanPreview = ({
  Future<Map<String, MediaPlan>> plans,
  Future<void> Function() cancel,
});

/// Thrown by the [PlanPreview.plans] of a cancelled preview.
final class PreviewCancelled implements Exception {
  const PreviewCancelled();
}

/// Where a preview of fixes stands ([planFixesOn]): its [step]
/// ([TaskStep.read], then [TaskStep.plan]) for the fix [index] (from 1) of
/// [total], whose title is [subject]; while reading, [done] of the [known]
/// projects read ([gatherFix]), null otherwise.
typedef PreviewProgress = ({
  TaskStep step,
  int index,
  int total,
  String subject,
  int? done,
  int? known,
});

/// Plans of the [fixes] of the library folder [root] (dry run, SPEC §5.8
/// step 4), by path of fix ([gatherFix], [planFix]), computed in one
/// isolate (nothing is written). A fix that cannot be gathered gets a plan
/// with no operation and its error as [ReportKind.fixFailed]. Where it
/// stands is given to [onProgress], throttled ([ProgressThrottle]).
///
/// The isolate is not killed on [PlanPreview.cancel] (on Windows, the
/// files it reads would stay open): it stops reading at the next chunk,
/// closing its files.
PlanPreview planFixesOn(
  String root,
  List<MigrationFix> fixes, {
  required Map<String, List<String>> usage,
  void Function(PreviewProgress progress)? onProgress,
}) {
  final port = ReceivePort();
  final plans = Completer<Map<String, MediaPlan>>();
  final ended = Completer<void>();
  SendPort? control;
  var cancelled = false;
  void end() {
    port.close();
    if (!ended.isCompleted) ended.complete();
  }

  port.listen((message) {
    switch (message) {
      case final SendPort port:
        control = port;
        if (cancelled) port.send(null);
      case final PreviewProgress progress:
        if (!plans.isCompleted) onProgress?.call(progress);
      case final Map<String, MediaPlan> result:
        if (!plans.isCompleted) plans.complete(result);
      case null:
        // The isolate ended.
        if (!plans.isCompleted) {
          // coverage:ignore-start
          // Cannot happen: the isolate sends its plans or an error first.
          plans.completeError(StateError('Preview ended without plans'));
          // coverage:ignore-end
        }
        end();
      default:
        // An uncaught error of the isolate: [error, stack].
        if (!plans.isCompleted) plans.completeError(StateError('$message'));
    }
  });
  Isolate.spawn(
    _preview,
    (port.sendPort, root, fixes, usage),
    onError: port.sendPort,
    onExit: port.sendPort,
  ).catchError((Object error) {
    // coverage:ignore-start
    // The isolate could not start (out of resources).
    if (!plans.isCompleted) plans.completeError(error);
    end();
    return Isolate.current;
    // coverage:ignore-end
  });
  return (
    plans: plans.future,
    cancel: () {
      if (!cancelled) {
        cancelled = true;
        control?.send(null);
        if (!plans.isCompleted) plans.completeError(const PreviewCancelled());
      }
      return ended.future;
    },
  );
}

/// Entry point of the isolate of [planFixesOn].
Future<void> _preview(
  (SendPort, String, List<MigrationFix>, Map<String, List<String>>) args,
) async {
  final (port, root, fixes, usage) = args;
  final storage = _CancellableStorage(MountedFolderStorage(root));
  final control = ReceivePort();
  control.listen((_) => storage.cancelled = true);
  port.send(control.sendPort);
  final throttle = ProgressThrottle();
  try {
    port.send({
      for (final (i, fix) in fixes.indexed)
        fix.path: await _planOrError(storage, fix, usage, (
          step, {
          done,
          known,
        }) {
          if (done == null) {
            throttle.reset();
          } else if (!throttle.pass(done, known!)) {
            return;
          }
          port.send((
            step: step,
            index: i + 1,
            total: fixes.length,
            subject: fix.target,
            done: done,
            known: known,
          ));
        }),
    });
  } on PreviewCancelled {
    // Nothing more to send.
  } finally {
    control.close();
  }
}

/// Read-only access to [_inner] that throws [PreviewCancelled] once
/// [cancelled], also between two chunks of a file being read (its file is
/// then closed).
final class _CancellableStorage implements RepositoryStorage {
  _CancellableStorage(this._inner);

  final RepositoryStorage _inner;
  var cancelled = false;

  void _check() {
    if (cancelled) throw const PreviewCancelled();
  }

  @override
  Future<List<StorageEntry>> list(String dir, {bool recursive = false}) {
    _check();
    return _inner.list(dir, recursive: recursive);
  }

  @override
  Future<StorageEntry?> stat(String path) {
    _check();
    return _inner.stat(path);
  }

  @override
  Stream<List<int>> read(String path) async* {
    _check();
    await for (final chunk in _inner.read(path)) {
      _check();
      yield chunk;
    }
  }

  // coverage:ignore-start
  // Never called: the preview only reads.
  @override
  Future<void> write(String path, Stream<List<int>> content) =>
      throw UnsupportedError('Preview: no write');

  @override
  Future<void> append(String path, List<int> bytes) =>
      throw UnsupportedError('Preview: no write');

  @override
  Future<void> move(String from, String to) =>
      throw UnsupportedError('Preview: no write');

  @override
  Future<void> createDirectory(String path) =>
      throw UnsupportedError('Preview: no write');

  @override
  Future<void> delete(String path) =>
      throw UnsupportedError('Preview: no write');

  @override
  Future<void> deleteEmptyDirectory(String path) =>
      throw UnsupportedError('Preview: no write');

  @override
  Future<void> setModified(String path, DateTime modified) =>
      throw UnsupportedError('Preview: no write');
  // coverage:ignore-end
}

/// The plan of [fix], or a plan with no operation and its error; tells
/// [progress] where it stands: each step as it starts, then the projects
/// read ([gatherFix]).
Future<MediaPlan> _planOrError(
  RepositoryStorage storage,
  MigrationFix fix,
  Map<String, List<String>> usage,
  void Function(TaskStep step, {int? done, int? known}) progress,
) async {
  try {
    progress(TaskStep.read);
    final facts = await gatherFix(
      storage,
      fix,
      onProgress: (done, known) =>
          progress(TaskStep.read, done: done, known: known),
    );
    progress(TaskStep.plan);
    return planFix(fix, facts, usage: usage);
  } on PreviewCancelled {
    rethrow;
  } on Object catch (error) {
    return (
      operations: const <MediaOperation>[],
      blocked: Report({
        ReportKind.fixFailed: [ReportItem(fix.path, '$error')],
      }),
    );
  }
}

/// What was done, [items] of the title and [byVersion], under the title and
/// the versions of the [planned] report when it is grouped; else all together.
Report _done(
  Report planned,
  Map<ReportKind, List<ReportItem>> items,
  Map<String, Map<ReportKind, List<ReportItem>>> byVersion,
) {
  if (planned.groups.isEmpty) {
    return Report({
      for (final kind in {
        ...items.keys,
        ...byVersion.values.expand((m) => m.keys),
      })
        kind: [
          ...?items[kind],
          for (final lines in byVersion.values) ...?lines[kind],
        ],
    });
  }
  final headers = {for (final v in planned.groups.first.versions) v.source: v};
  return Report.grouped([
    ReportTitleGroup(planned.groups.first.title, Report(items), [
      for (final MapEntry(key: source, value: lines) in byVersion.entries)
        ReportVersionGroup(
          source,
          headers[source]?.label ?? source,
          report: Report(lines),
        ),
    ]),
  ]);
}
