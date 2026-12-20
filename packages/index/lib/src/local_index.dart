import 'dart:convert';

import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:sqlite3/sqlite3.dart' hide Version;

/// Computes the content hash of the file at [path] (relative to the library
/// root), e.g. [xxh3Hasher] (SPEC §7.1).
typedef FileHasher = Future<String> Function(String path);

/// A file tracked by the index.
typedef IndexedFile = ({String path, FileStamp stamp, String? hash});

/// An issue of a library: a [ScanResult.issues] item, or a corrupted
/// ([ReportKind.corrupted]) or orphan node ([ReportKind.orphanNode]) file,
/// with the root it was found in.
typedef LibraryIssue = ({
  LibraryId library,
  RootKind source,
  ReportKind kind,
  ReportItem item,
});

/// Rows of one root of a library: its id and the name of the root
/// ([RootKind.name]).
typedef _Key = (LibraryId, String);

const _schemaVersion = 21;

/// Milliseconds a writing connection waits for another writer: a library
/// write lasts a few seconds at most.
const _busyTimeout = 60000;

const _schema = '''
CREATE TABLE libraries (
  id TEXT PRIMARY KEY,
  json TEXT NOT NULL
);
CREATE TABLE sources (
  library_id TEXT NOT NULL REFERENCES libraries(id) ON DELETE CASCADE,
  source TEXT NOT NULL,
  journal_folder TEXT,
  journal_line INTEGER,
  PRIMARY KEY (library_id, source)
);
CREATE TABLE nodes (
  library_id TEXT NOT NULL REFERENCES libraries(id) ON DELETE CASCADE,
  source TEXT NOT NULL,
  path TEXT NOT NULL,
  node_id TEXT NOT NULL,
  level TEXT NOT NULL,
  json TEXT NOT NULL,
  PRIMARY KEY (library_id, source, path)
);
CREATE TABLE titles (
  library_id TEXT NOT NULL REFERENCES libraries(id) ON DELETE CASCADE,
  source TEXT NOT NULL,
  path TEXT NOT NULL,
  id TEXT NOT NULL,
  levels TEXT NOT NULL,
  tags TEXT NOT NULL,
  version_statuses TEXT NOT NULL,
  trash_size INTEGER NOT NULL,
  trashed_versions INTEGER NOT NULL,
  backup_count INTEGER NOT NULL,
  PRIMARY KEY (library_id, source, path)
);
CREATE TABLE versions (
  library_id TEXT NOT NULL REFERENCES libraries(id) ON DELETE CASCADE,
  source TEXT NOT NULL,
  title_path TEXT NOT NULL,
  file_name TEXT NOT NULL,
  folder TEXT,
  size INTEGER NOT NULL,
  sizes TEXT NOT NULL,
  sample_rate INTEGER,
  modified INTEGER NOT NULL,
  version_id TEXT,
  owner TEXT,
  label TEXT,
  tempo REAL,
  length REAL,
  track_count INTEGER,
  item_count INTEGER,
  plugins TEXT NOT NULL,
  media TEXT NOT NULL,
  record_path TEXT,
  render_file TEXT,
  named_files TEXT NOT NULL,
  candidate INTEGER NOT NULL,
  PRIMARY KEY (library_id, source, title_path, file_name)
);
CREATE TABLE candidates (
  library_id TEXT NOT NULL REFERENCES libraries(id) ON DELETE CASCADE,
  source TEXT NOT NULL,
  root TEXT NOT NULL,
  title TEXT,
  PRIMARY KEY (library_id, source, root)
);
CREATE TABLE files (
  library_id TEXT NOT NULL REFERENCES libraries(id) ON DELETE CASCADE,
  source TEXT NOT NULL,
  path TEXT NOT NULL,
  size INTEGER NOT NULL,
  modified INTEGER NOT NULL,
  hash TEXT,
  PRIMARY KEY (library_id, source, path)
);

CREATE TABLE issues (
  library_id TEXT NOT NULL REFERENCES libraries(id) ON DELETE CASCADE,
  source TEXT NOT NULL,
  kind TEXT NOT NULL,
  path TEXT NOT NULL,
  detail TEXT,
  level TEXT,
  target TEXT,
  candidate TEXT
);
CREATE INDEX issues_by_candidate ON issues (library_id, source, candidate);
CREATE INDEX issues_by_path ON issues (library_id, source, path);
''';

const _tables = [
  'issues',
  'candidates',
  // Dropped in schema 11; kept here so that an older index drops it.
  'subprojects',
  'files',
  'sources',
  'versions',
  'titles',
  'nodes',
  'libraries',
];

/// Local SQLite index of libraries, titles, versions and file hashes
/// (SPEC §7.1, §8). It is a cache of the file system: it is rebuilt from
/// scratch when its schema changes.
final class LocalIndex {
  LocalIndex._(this._db, {bool readOnly = false}) {
    _db.execute('PRAGMA foreign_keys = ON');
    if (!readOnly && _db.userVersion != _schemaVersion) {
      _transaction(() {
        for (final t in _tables) {
          _db.execute('DROP TABLE IF EXISTS $t');
        }
        _db.execute(_schema);
        _db.userVersion = _schemaVersion;
      });
    }
  }

  /// Opens (or creates) the index database at [path], rebuilt if its schema
  /// changed. A writing connection waits for the others to finish their
  /// writes; one per isolate that writes ([scanIntoIndex]).
  ///
  /// A [readOnly] connection (the UI isolate) neither creates nor rebuilds
  /// the database ([createIndex] does it first) and fails on any write
  /// instead of blocking. Thanks to WAL, its reads never wait for a writer
  /// and see each write whole.
  factory LocalIndex.open(String path, {bool readOnly = false}) {
    if (readOnly) {
      return LocalIndex._(
        sqlite3.open(path, mode: OpenMode.readOnly),
        readOnly: true,
      );
    }
    final db = sqlite3.open(path);
    db
      ..execute('PRAGMA busy_timeout = $_busyTimeout')
      ..execute('PRAGMA journal_mode = WAL');
    return LocalIndex._(db);
  }

  factory LocalIndex.inMemory() => LocalIndex._(sqlite3.openInMemory());

  final Database _db;

  void close() => _db.close();

  /// Stores [library] and the result of its latest [scan] of the root
  /// [source] (#181), with the position of the migration journals it took
  /// into account; what is stored for its other root is left. File hashes
  /// are kept for files whose stamp did not change, and cleared otherwise.
  void update(
    Library library,
    ScanResult scan, {
    RootKind source = RootKind.workspace,
  }) {
    final id = library.id;
    final src = source.name;
    _transaction(() {
      _db.execute(
        'INSERT INTO libraries (id, json) VALUES (?, ?) '
        'ON CONFLICT (id) DO UPDATE SET json = excluded.json',
        [id, jsonEncode(library.toJson())],
      );
      _db.execute(
        'INSERT INTO sources (library_id, source, journal_folder, '
        'journal_line) VALUES (?, ?, ?, ?) '
        'ON CONFLICT (library_id, source) DO UPDATE SET '
        'journal_folder = excluded.journal_folder, '
        'journal_line = excluded.journal_line',
        [id, src, scan.journalPosition?.folder, scan.journalPosition?.line],
      );
      for (final t in ['nodes', 'titles', 'versions', 'issues', 'candidates']) {
        _db.execute('DELETE FROM $t WHERE library_id = ? AND source = ?', [
          id,
          src,
        ]);
      }
      final key = (id, src);
      _insertNodes(key, scan.nodes);
      _insertTitles(key, scan.titles);
      _insertCandidates(key, scan.candidates, scan.titles);
      _insertIssues(
        key,
        scan.issues,
        scan.corrupted,
        scan.orphanNodes,
        candidates: scan.candidates,
      );
      _updateFiles(key, scan.stamps);
    });
  }

  /// Stores the result of [scanTitle] for the title folder [titlePath] of
  /// [library] in its root [source] (SPEC §8): its node, title, candidate
  /// and projects, and the files and issues below its folder replace the
  /// stored ones; the issues of the folder itself (its level) are left.
  /// Duplicated version identifiers, which span titles, are then found
  /// again from the indexed projects of that root; versions known by
  /// another title are left to the next full scan. File hashes are kept
  /// for files whose stamp did not change.
  void updateTitle(
    Library library,
    String titlePath,
    TitleScan scan, {
    RootKind source = RootKind.workspace,
  }) {
    final id = library.id;
    final src = source.name;
    final key = (id, src);
    final prefix = titlePath.isEmpty ? '' : '$titlePath/';
    const below =
        'library_id = ?1 AND source = ?2 '
        'AND substr(path, 1, length(?3)) = ?3';
    _transaction(() {
      _db.execute('UPDATE libraries SET json = ? WHERE id = ?', [
        jsonEncode(library.toJson()),
        id,
      ]);
      for (final (table, column) in [
        ('nodes', 'path'),
        ('titles', 'path'),
        ('versions', 'title_path'),
        ('candidates', 'root'),
      ]) {
        _db.execute(
          'DELETE FROM $table WHERE library_id = ? AND source = ? '
          'AND $column = ?',
          [id, src, titlePath],
        );
      }
      _db.execute('DELETE FROM issues WHERE $below', [id, src, prefix]);
      final nodes = {titlePath: ?scan.node};
      final titles = [?scan.title];
      final candidates = [?scan.candidate];
      _insertNodes(key, nodes);
      _insertTitles(key, titles);
      _insertCandidates(key, candidates, titles);
      _insertIssues(
        key,
        scan.issues,
        scan.corrupted,
        scan.orphanNodes,
        candidates: candidates,
      );
      _updateFiles(key, scan.stamps, prefix: prefix);
      _db.execute(
        'DELETE FROM issues WHERE library_id = ? AND source = ? AND kind = ?',
        [id, src, ReportKind.duplicateVersionId.name],
      );
      // Versions inside a copied version folder are not duplicates.
      _insertAll(
        'WITH p AS (SELECT *, title_path || '
        "CASE title_path WHEN '' THEN '' ELSE '/' END || file_name AS path "
        'FROM versions WHERE library_id = ?1 AND source = ?2 '
        'AND version_id IS NOT NULL), '
        'v AS (SELECT * FROM p WHERE NOT EXISTS (SELECT 1 FROM issues i '
        'WHERE i.library_id = ?1 AND i.source = ?2 AND i.kind = ?4 '
        "AND substr(p.path, 1, length(i.path) + 1) = i.path || '/')) "
        'INSERT INTO issues (library_id, source, kind, path, detail, '
        'candidate) SELECT library_id, source, ?3, path, version_id, '
        'title_path FROM v WHERE version_id IN (SELECT version_id FROM v '
        'GROUP BY version_id HAVING count(*) > 1)',
        [
          [
            id,
            src,
            ReportKind.duplicateVersionId.name,
            ReportKind.projectCopy.name,
          ],
        ],
      );
    });
  }

  /// Stores [nodes] with their raw content: the next scan reuses it while
  /// the node file is unchanged, whether the node has a title or not.
  void _insertNodes(_Key key, Map<String, NodeFile> nodes) => _insertAll(
    'INSERT INTO nodes (library_id, source, path, node_id, level, json) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    [
      for (final e in nodes.entries)
        [
          key.$1,
          key.$2,
          e.key,
          e.value.id,
          e.value.level,
          jsonEncode(e.value.toJson()),
        ],
    ],
  );

  void _insertTitles(_Key key, List<Title> titles) {
    _insertAll(
      'INSERT INTO titles (library_id, source, path, id, levels, tags, '
      'version_statuses, trash_size, trashed_versions, backup_count) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        for (final t in titles)
          [
            key.$1,
            key.$2,
            t.path,
            t.id,
            jsonEncode(t.levels),
            jsonEncode(t.tags),
            jsonEncode(t.versionStatuses),
            t.trashSize,
            t.trashedVersions,
            t.backupCount,
          ],
      ],
    );
    _insertVersions(key, [
      for (final t in titles)
        for (final v in t.versions) (t.path, v),
    ]);
  }

  /// Stores [candidates] with the projects of each one that are not a
  /// version of its indexed title, among [titles] (SPEC §5.8 step 3).
  void _insertCandidates(
    _Key key,
    List<ScanCandidate> candidates,
    List<Title> titles,
  ) {
    _insertAll(
      'INSERT INTO candidates (library_id, source, root, title) '
      'VALUES (?, ?, ?, ?)',
      [
        for (final c in candidates) [key.$1, key.$2, c.root, c.title],
      ],
    );
    final versions = {
      for (final t in titles)
        for (final v in t.versions) joinPath(t.path, v.fileName),
    };
    _insertVersions(key, candidate: true, [
      for (final c in candidates)
        for (final v in c.versions)
          if (!versions.contains(joinPath(c.root, v.fileName))) (c.root, v),
    ]);
  }

  /// Stores [versions], each with the folder it is relative to; projects of
  /// a [candidate] only, not versions of a title.
  void _insertVersions(
    _Key key,
    List<(String, Version)> versions, {
    bool candidate = false,
  }) {
    _insertAll(
      'INSERT INTO versions (library_id, source, title_path, file_name, '
      'folder, size, sizes, sample_rate, modified, version_id, owner, label, '
      'tempo, length, track_count, item_count, plugins, media, record_path, '
      'render_file, named_files, candidate) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, '
      '?)',
      [
        for (final (path, v) in versions)
          [
            key.$1,
            key.$2,
            path,
            v.fileName,
            v.folder,
            v.size,
            jsonEncode({for (final e in v.sizes.entries) e.key.name: e.value}),
            v.sampleRate,
            v.modified.microsecondsSinceEpoch,
            v.metadata?.id,
            v.metadata?.owner,
            v.metadata?.label,
            v.tempo,
            v.length,
            v.trackCount,
            v.itemCount,
            jsonEncode([for (final p in v.plugins) p.toJson()]),
            jsonEncode(v.media),
            v.recordPath,
            v.renderFile,
            jsonEncode(v.namedFiles),
            candidate ? 1 : 0,
          ],
      ],
    );
  }

  /// Stores [issues]: one row per issue of each of the [candidates], its
  /// root as group key, then the others without key.
  void _insertIssues(
    _Key key,
    Report issues,
    List<String> corrupted,
    List<String> orphanNodes, {
    List<ScanCandidate> candidates = const [],
  }) {
    final grouped = {
      for (final c in candidates)
        for (final (kind, items) in c.issues.sections)
          for (final i in items) (kind, i),
    };
    List<Object?> row(ReportKind kind, ReportItem i, String? candidate) => [
      key.$1,
      key.$2,
      kind.name,
      i.path,
      i.detail,
      i.level?.key,
      i.target,
      candidate,
    ];
    _insertAll(
      'INSERT INTO issues '
      '(library_id, source, kind, path, detail, level, target, candidate) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        for (final c in candidates)
          for (final (kind, items) in c.issues.sections)
            for (final i in items) row(kind, i, c.root),
        for (final (kind, items) in issues.sections)
          for (final i in items)
            if (!grouped.contains((kind, i))) row(kind, i, null),
        for (final p in corrupted)
          row(ReportKind.corrupted, ReportItem(p), null),
        for (final p in orphanNodes)
          row(ReportKind.orphanNode, ReportItem(p), null),
      ],
    );
  }

  /// Replaces the stamps of the files of [key] whose path starts with
  /// [prefix] by [stamps].
  void _updateFiles(
    _Key key,
    Map<String, FileStamp> stamps, {
    String prefix = '',
  }) {
    final existing = _stamps(key, prefix: prefix);
    final upsert = _db.prepare(
      'INSERT INTO files (library_id, source, path, size, modified) '
      'VALUES (?, ?, ?, ?, ?) '
      'ON CONFLICT (library_id, source, path) DO UPDATE SET '
      'size = excluded.size, modified = excluded.modified, hash = NULL',
    );
    final delete = _db.prepare(
      'DELETE FROM files WHERE library_id = ? AND source = ? AND path = ?',
    );
    try {
      for (final e in stamps.entries) {
        if (existing.remove(e.key) == e.value) continue;
        upsert.execute([
          key.$1,
          key.$2,
          e.key,
          e.value.size,
          e.value.modified.microsecondsSinceEpoch,
        ]);
      }
      for (final path in existing.keys) {
        delete.execute([key.$1, key.$2, path]);
      }
    } finally {
      upsert.close();
      delete.close();
    }
  }

  /// Position of the migration journals taken into account by the last scan
  /// stored for the root [source] of [id], or null if none.
  JournalPosition? journalPosition(
    LibraryId id, {
    RootKind source = RootKind.workspace,
  }) {
    final rows = _db.select(
      'SELECT journal_folder, journal_line FROM sources '
      'WHERE library_id = ? AND source = ?',
      [id, source.name],
    );
    return switch (rows.firstOrNull) {
      {'journal_folder': final String folder, 'journal_line': final int line} =>
        (folder: folder, line: line),
      _ => null,
    };
  }

  /// Removes [id] and everything indexed for it.
  void removeLibrary(LibraryId id) =>
      _db.execute('DELETE FROM libraries WHERE id = ?', [id]);

  /// Indexed libraries.
  List<Library> libraries() => [
    for (final r in _db.select('SELECT json FROM libraries ORDER BY id'))
      Library.fromJson((jsonDecode(r['json'] as String) as Map).cast()),
  ];

  /// Titles of all libraries (or of [library]), of both roots, sorted by
  /// library, path then root, with their versions: the startup view (SPEC
  /// §8).
  List<Title> titles({LibraryId? library}) =>
      _snapshot(() => _titles(library: library));

  /// [titles], only those of [source] when set, only the one at [path]
  /// when set (with [library] and [source]).
  List<Title> _titles({LibraryId? library, RootKind? source, String? path}) {
    const where =
        'WHERE (?1 IS NULL OR library_id = ?1) '
        'AND (?2 IS NULL OR source = ?2)';
    final args = [library, source?.name, path];
    final versions = <(String, String, String), List<Version>>{};
    for (final r in _db.select(
      'SELECT * FROM versions $where AND (?3 IS NULL OR title_path = ?3) '
      'AND candidate = 0 ORDER BY file_name',
      args,
    )) {
      final key = (
        r['library_id'] as String,
        r['source'] as String,
        r['title_path'] as String,
      );
      versions.putIfAbsent(key, () => []).add(_version(r));
    }
    return [
      for (final r in _db.select(
        'SELECT * FROM titles $where AND (?3 IS NULL OR path = ?3) '
        'ORDER BY library_id, path, source',
        args,
      ))
        Title(
          id: NodeId(r['id'] as String),
          libraryId: LibraryId(r['library_id'] as String),
          path: r['path'] as String,
          levels: (jsonDecode(r['levels'] as String) as Map).cast(),
          tags: (jsonDecode(r['tags'] as String) as List).cast(),
          versions:
              versions[(r['library_id'], r['source'], r['path'])] ?? const [],
          versionStatuses: _stringMap(r['version_statuses'] as String),
          trashSize: r['trash_size'] as int,
          trashedVersions: r['trashed_versions'] as int,
          backupCount: r['backup_count'] as int,
          source: RootKind.values.byName(r['source'] as String),
        ),
    ];
  }

  /// Last scan stored for the root [source] of [id], with its journal
  /// position (read together), to rescan incrementally after a restart;
  /// null if that root of the library was never indexed.
  ScanResult? scanResult(
    LibraryId id, {
    RootKind source = RootKind.workspace,
  }) => _snapshot(() => _scanResult(id, source));

  ScanResult? _scanResult(LibraryId id, RootKind source) {
    final library = _library(id);
    if (library == null) return null;
    final position = _db.select(
      'SELECT 1 FROM sources WHERE library_id = ? AND source = ?',
      [id, source.name],
    );
    if (position.isEmpty) return null;
    final key = (id, source.name);
    final stored = _issues(library: id, source: source);
    List<String> paths(ReportKind kind) => [
      for (final i in stored)
        if (i.kind == kind) i.item.path,
    ];
    return ScanResult(
      candidates: _candidates(key, layout: library.layout),
      titles: _titles(library: id, source: source),
      nodes: _nodes(key),
      issues: Report({
        for (final kind in {
          for (final i in stored) i.kind,
        }.difference({ReportKind.corrupted, ReportKind.orphanNode}))
          kind: [
            for (final i in stored)
              if (i.kind == kind) i.item,
          ],
      }),
      corrupted: paths(ReportKind.corrupted),
      orphanNodes: paths(ReportKind.orphanNode),
      stamps: _stamps(key),
      freeTree: library.isFreeTree,
      journalPosition: journalPosition(id, source: source),
    );
  }

  /// The stored rows that [scanTitle] reuses for the title [titlePath] of
  /// the root [source] of [id]: the title, its node, and the stamps below
  /// its folder, without loading the rest of the library (SPEC §8). Null if
  /// no such title is indexed.
  ScanResult? storedTitle(
    LibraryId id,
    String titlePath, {
    RootKind source = RootKind.workspace,
  }) => _snapshot(() => _storedTitle(id, titlePath, source));

  ScanResult? _storedTitle(LibraryId id, String titlePath, RootKind source) {
    final title = _titles(
      library: id,
      source: source,
      path: titlePath,
    ).firstOrNull;
    if (title == null) return null;
    final key = (id, source.name);
    final prefix = titlePath.isEmpty ? '' : '$titlePath/';
    return ScanResult(
      titles: [title],
      nodes: _nodes(key, path: titlePath),
      stamps: _stamps(key, prefix: prefix),
      candidates: _candidates(
        key,
        root: titlePath,
        layout: _library(id)?.layout,
      ),
      journalPosition: journalPosition(id, source: source),
    );
  }

  /// Stored library [id]; null if not indexed.
  Library? _library(LibraryId id) {
    final rows = _db.select('SELECT json FROM libraries WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    return Library.fromJson(
      (jsonDecode(rows.single['json'] as String) as Map).cast(),
    );
  }

  /// Stored candidates of [key] (only the one at [root] when set), with
  /// their projects and issues; expected levels carry the labels of
  /// [layout].
  List<ScanCandidate> _candidates(_Key key, {String? root, Layout? layout}) {
    final versions = <String, List<Version>>{};
    for (final r in _db.select(
      'SELECT v.* FROM versions v JOIN candidates c '
      'ON c.library_id = v.library_id AND c.source = v.source '
      'AND c.root = v.title_path '
      'WHERE v.library_id = ?1 AND v.source = ?2 '
      'AND (?3 IS NULL OR c.root = ?3) ORDER BY v.file_name',
      [key.$1, key.$2, root],
    )) {
      versions
          .putIfAbsent(r['title_path'] as String, () => [])
          .add(_version(r));
    }
    final issues = <String, Map<ReportKind, List<ReportItem>>>{};
    for (final r in _db.select(
      'SELECT * FROM issues WHERE library_id = ?1 AND source = ?2 '
      'AND candidate IS NOT NULL AND (?3 IS NULL OR candidate = ?3) '
      'ORDER BY path',
      [key.$1, key.$2, root],
    )) {
      issues
          .putIfAbsent(r['candidate'] as String, () => {})
          .putIfAbsent(ReportKind.values.byName(r['kind'] as String), () => [])
          .add(_item(r, layout));
    }
    return [
      for (final r in _db.select(
        'SELECT * FROM candidates WHERE library_id = ?1 AND source = ?2 '
        'AND (?3 IS NULL OR root = ?3) ORDER BY root',
        [key.$1, key.$2, root],
      ))
        ScanCandidate(
          root: r['root'] as String,
          title: r['title'] as String?,
          versions: versions[r['root']] ?? const [],
          issues: Report({
            for (final kind in ReportKind.values)
              kind: ?issues[r['root']]?[kind],
          }),
        ),
    ];
  }

  /// Stored node files of [key] (only the one at [path] when set).
  Map<String, NodeFile> _nodes(_Key key, {String? path}) => {
    for (final r in _db.select(
      'SELECT path, json FROM nodes WHERE library_id = ?1 AND source = ?2 '
      'AND (?3 IS NULL OR path = ?3)',
      [key.$1, key.$2, path],
    ))
      r['path'] as String: NodeFile.fromJson(
        (jsonDecode(r['json'] as String) as Map).cast(),
      ),
  };

  /// Stored stamps of the files of [key] whose path starts with [prefix].
  Map<String, FileStamp> _stamps(_Key key, {String prefix = ''}) => {
    for (final r in _db.select(
      'SELECT path, size, modified FROM files WHERE library_id = ?1 '
      'AND source = ?2 AND substr(path, 1, length(?3)) = ?3',
      [key.$1, key.$2, prefix],
    ))
      r['path'] as String: (
        size: r['size'] as int,
        modified: DateTime.fromMicrosecondsSinceEpoch(r['modified'] as int),
      ),
  };

  /// Issues ("To sort", SPEC §5.2) of [library], or of all libraries, of
  /// [kind] if set, of both roots; sorted by library, kind (display order)
  /// then path.
  /// Expected levels carry the labels of their library's layout.
  List<LibraryIssue> issues({LibraryId? library, ReportKind? kind}) =>
      _snapshot(() => _issues(library: library, kind: kind));

  /// The issues of the root [source] of [library] whose path is [path]
  /// (e.g. the project of a version), by kind then detail order.
  List<LibraryIssue> issuesAt(
    LibraryId library,
    RootKind source,
    String path,
  ) => _snapshot(() => _issues(library: library, source: source, path: path));

  /// The issues of the root [source] of [library] found for the title
  /// candidate whose folder is [root] (the layout issues of a title, and
  /// those of its projects).
  List<LibraryIssue> issuesOfCandidate(
    LibraryId library,
    RootKind source,
    String root,
  ) => _snapshot(
    () => _issues(library: library, source: source, candidate: root),
  );

  /// [issues], only those of [source], [path] and [candidate] when set.
  List<LibraryIssue> _issues({
    LibraryId? library,
    RootKind? source,
    ReportKind? kind,
    String? path,
    String? candidate,
  }) {
    final layouts = {
      for (final r in _db.select('SELECT id, json FROM libraries'))
        r['id'] as String: Library.fromJson(
          (jsonDecode(r['json'] as String) as Map).cast(),
        ).layout,
    };
    // An issue of several candidates (an unknown folder above them) once.
    final rows = _db.select(
      'SELECT DISTINCT library_id, source, kind, path, detail, level, target '
      'FROM issues WHERE (?1 IS NULL OR library_id = ?1) '
      'AND (?2 IS NULL OR source = ?2) AND (?3 IS NULL OR kind = ?3) '
      'AND (?4 IS NULL OR path = ?4) AND (?5 IS NULL OR candidate = ?5)',
      [library, source?.name, kind?.name, path, candidate],
    );
    return [
      for (final r in rows)
        (
          library: LibraryId(r['library_id'] as String),
          source: RootKind.values.byName(r['source'] as String),
          kind: ReportKind.values.byName(r['kind'] as String),
          item: _item(r, layouts[r['library_id']]),
        ),
    ]..sort(
      (a, b) => switch ((
        a.library.compareTo(b.library),
        a.kind.index.compareTo(b.kind.index),
      )) {
        (0, 0) => a.item.path.compareTo(b.item.path),
        (0, final byKind) => byKind,
        (final byLibrary, _) => byLibrary,
      },
    );
  }

  /// Stored hash of [path] in the root [source] of [id], or null if not
  /// computed yet.
  String? hashOf(
    LibraryId id,
    String path, {
    RootKind source = RootKind.workspace,
  }) {
    final rows = _db.select(
      'SELECT hash FROM files WHERE library_id = ? AND source = ? AND path = ?',
      [id, source.name, path],
    );
    return rows.isEmpty ? null : rows.first['hash'] as String?;
  }

  /// Stores the [hash] of [path] of the root [source] of [id] computed for
  /// [stamp]. Ignored if the file is no longer indexed with that stamp
  /// (changed since). Returns whether the hash was stored.
  bool setHash(
    LibraryId id,
    String path,
    FileStamp stamp,
    String hash, {
    RootKind source = RootKind.workspace,
  }) {
    _db.execute(
      'UPDATE files SET hash = ? WHERE library_id = ? AND source = ? '
      'AND path = ? AND size = ? AND modified = ?',
      [
        hash,
        id,
        source.name,
        path,
        stamp.size,
        stamp.modified.microsecondsSinceEpoch,
      ],
    );
    return _db.updatedRows > 0;
  }

  /// Hashes every unhashed file of the root [source] of [id] with [hasher]
  /// (which should run in an isolate), storing each hash as soon as it is
  /// computed. Returns the number of hashes stored.
  Future<int> hashPending(
    LibraryId id,
    FileHasher hasher, {
    RootKind source = RootKind.workspace,
  }) async {
    var count = 0;
    for (final f in files(id, unhashedOnly: true, source: source)) {
      final hash = await hasher(f.path);
      if (setHash(id, f.path, f.stamp, hash, source: source)) count++;
    }
    return count;
  }

  /// Files of the root [source] of [id] (only those without a hash, new or
  /// changed, if [unhashedOnly]; only those below the folder [below] if
  /// set), sorted by path so that the files of a title are processed
  /// together.
  List<IndexedFile> files(
    LibraryId id, {
    bool unhashedOnly = false,
    String? below,
    RootKind source = RootKind.workspace,
  }) => [
    for (final r in _db.select(
      'SELECT path, size, modified, hash FROM files WHERE library_id = ?1 '
      'AND source = ?3 '
      'AND (?2 IS NULL OR substr(path, 1, length(?2)) = ?2) '
      '${unhashedOnly ? 'AND hash IS NULL ' : ''}ORDER BY path',
      [
        id,
        below == null ? null : (below.isEmpty ? '' : '$below/'),
        source.name,
      ],
    ))
      (
        path: r['path'] as String,
        stamp: (
          size: r['size'] as int,
          modified: DateTime.fromMicrosecondsSinceEpoch(r['modified'] as int),
        ),
        hash: r['hash'] as String?,
      ),
  ];

  /// Issue item of the row [r], its expected level with the label of
  /// [layout].
  static ReportItem _item(Row r, Layout? layout) =>
      switch (r['level'] as String?) {
        null => ReportItem(r['path'] as String, r['detail'] as String?),
        final key => ReportItem.misplaced(
          r['path'] as String,
          level:
              layout?.levels.where((l) => l.key == key).firstOrNull ??
              LayoutLevel(key),
          target: r['target'] as String?,
        ),
      };

  static Version _version(Row r) {
    final versionId = r['version_id'] as String?;
    return Version(
      fileName: r['file_name'] as String,
      modified: DateTime.fromMicrosecondsSinceEpoch(r['modified'] as int),
      size: r['size'] as int,
      folder: r['folder'] as String?,
      sizes: {
        for (final e in (jsonDecode(r['sizes'] as String) as Map).entries)
          SizeCategory.values.byName(e.key as String): e.value as int,
      },
      sampleRate: r['sample_rate'] as int?,
      metadata: versionId == null
          ? null
          : VersionMetadata(
              id: VersionId(versionId),
              owner: r['owner'] as MemberId?,
              label: r['label'] as String? ?? '',
            ),
      tempo: (r['tempo'] as num?)?.toDouble(),
      length: (r['length'] as num?)?.toDouble(),
      trackCount: r['track_count'] as int?,
      itemCount: r['item_count'] as int?,
      plugins: [
        for (final p in jsonDecode(r['plugins'] as String) as List)
          PluginRef.fromJson((p as Map).cast()),
      ],
      media: (jsonDecode(r['media'] as String) as List).cast(),
      recordPath: r['record_path'] as String?,
      renderFile: r['render_file'] as String?,
      namedFiles: (jsonDecode(r['named_files'] as String) as List).cast(),
    );
  }

  static Map<String, String> _stringMap(String json) => {
    for (final e in (jsonDecode(json) as Map).entries)
      e.key as String: e.value as String,
  };

  void _insertAll(String sql, List<List<Object?>> rows) {
    final statement = _db.prepare(sql);
    try {
      for (final row in rows) {
        statement.execute(row);
      }
    } finally {
      statement.close();
    }
  }

  /// Runs the reads of [body] on one state of the database: never a mix of
  /// the states before and after a write of another connection.
  T _snapshot<T>(T Function() body) {
    if (!_db.autocommit) return body();
    _db.execute('BEGIN');
    try {
      return body();
    } finally {
      _db.execute('COMMIT');
    }
  }

  /// Runs [body] as one write transaction, taking the write lock first (a
  /// read-then-write transaction could not wait for another writer).
  void _transaction(void Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }
}
