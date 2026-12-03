import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:reaharvest_domain/reaharvest_domain.dart';

/// Local member identity, created on first launch and used in all modes as
/// version owner (SPEC §5.1).
final class LocalIdentity {
  const LocalIdentity(this.memberId, this.displayName);

  final MemberId memberId;
  final String displayName;

  LocalIdentity withDisplayName(String name) => LocalIdentity(memberId, name);

  Map<String, Object?> toJson() => {
    'memberId': memberId,
    'displayName': displayName,
  };

  static LocalIdentity fromJson(Map<String, Object?> json) => LocalIdentity(
    MemberId(json['memberId'] as String),
    json['displayName'] as String,
  );
}

/// A library configured on this machine (SPEC §5.1). Mode and layout live in
/// the library's `.library.json`.
final class LibraryEntry {
  const LibraryEntry({
    required this.id,
    required this.displayName,
    required this.workspaceRoot,
    this.repositoryRoot,
    this.templatesFolder,
  });

  final LibraryId id;
  final String displayName;
  final String workspaceRoot;

  /// Repository root (cloud and collab modes only).
  final String? repositoryRoot;

  /// Templates folder specific to this library.
  final String? templatesFolder;

  /// Folder holding `.library.json`.
  String get libraryRoot => repositoryRoot ?? workspaceRoot;

  List<String> get roots => [workspaceRoot, ?repositoryRoot];

  /// The kinds of [roots], in the same order.
  List<RootKind> get rootKinds => [
    RootKind.workspace,
    if (repositoryRoot != null) RootKind.repository,
  ];

  /// Folder of the root [kind]; the workspace when [kind] is the repository
  /// of a library without one.
  String rootOf(RootKind kind) => switch (kind) {
    RootKind.workspace => workspaceRoot,
    RootKind.repository => repositoryRoot ?? workspaceRoot,
  };

  Map<String, Object?> toJson() => {
    'libraryId': id,
    'displayName': displayName,
    'workspaceRoot': workspaceRoot,
    'repositoryRoot': ?repositoryRoot,
    'templatesFolder': ?templatesFolder,
  };

  static LibraryEntry fromJson(Map<String, Object?> json) => LibraryEntry(
    id: LibraryId(json['libraryId'] as String),
    displayName: json['displayName'] as String,
    workspaceRoot: json['workspaceRoot'] as String,
    repositoryRoot: json['repositoryRoot'] as String?,
    templatesFolder: json['templatesFolder'] as String?,
  );
}

/// How the titles are displayed (SPEC §5.2).
enum DisplayMode { cards, list, tree }

/// Combinable title filters (SPEC §5.2). An empty set does not filter.
final class TitleFilter {
  const TitleFilter({
    this.levels = const {},
    this.libraries = const {},
    this.modes = const {},
    this.statuses = const {},
    this.owners = const {},
    this.tags = const {},
    this.missingPlugins = false,
    this.missingMedia = false,
    this.noVersion = false,
    this.toAdopt = false,
  });

  /// Accepted values, by level key (e.g. `artist`).
  final Map<String, Set<String>> levels;
  final Set<LibraryId> libraries;
  final Set<LibraryMode> modes;

  /// Accepted title status keys.
  final Set<String> statuses;

  /// Accepted version owners: a title matches if one of its versions does.
  final Set<MemberId> owners;

  /// Accepted free tags (ignoring case): a title matches if it holds one.
  final Set<String> tags;

  /// Only titles with a version using a plugin missing on this machine.
  final bool missingPlugins;

  /// Only titles with a version whose referenced media is missing.
  final bool missingMedia;

  /// Only titles whose versions are all in the trash.
  final bool noVersion;

  /// Only titles with a version to adopt (no metadata, SPEC §4.2).
  final bool toAdopt;

  bool get isEmpty =>
      levels.values.every((v) => v.isEmpty) &&
      libraries.isEmpty &&
      modes.isEmpty &&
      statuses.isEmpty &&
      owners.isEmpty &&
      tags.isEmpty &&
      !missingPlugins &&
      !missingMedia &&
      !noVersion &&
      !toAdopt;

  /// Copy accepting [values] for the level [key] (empty: no level filter).
  TitleFilter withLevel(String key, Set<String> values) => copyWith(
    levels: {
      for (final e in levels.entries)
        if (e.key != key) e.key: e.value,
      if (values.isNotEmpty) key: values,
    },
  );

  TitleFilter copyWith({
    Map<String, Set<String>>? levels,
    Set<LibraryId>? libraries,
    Set<LibraryMode>? modes,
    Set<String>? statuses,
    Set<MemberId>? owners,
    Set<String>? tags,
    bool? missingPlugins,
    bool? missingMedia,
    bool? noVersion,
    bool? toAdopt,
  }) => TitleFilter(
    levels: levels ?? this.levels,
    libraries: libraries ?? this.libraries,
    modes: modes ?? this.modes,
    statuses: statuses ?? this.statuses,
    owners: owners ?? this.owners,
    tags: tags ?? this.tags,
    missingPlugins: missingPlugins ?? this.missingPlugins,
    missingMedia: missingMedia ?? this.missingMedia,
    noVersion: noVersion ?? this.noVersion,
    toAdopt: toAdopt ?? this.toAdopt,
  );

  Map<String, Object?> toJson() => {
    if (levels.isNotEmpty)
      'levels': {for (final e in levels.entries) e.key: e.value.toList()},
    if (libraries.isNotEmpty) 'libraries': libraries.toList(),
    if (modes.isNotEmpty) 'modes': [for (final m in modes) m.name],
    if (statuses.isNotEmpty) 'statuses': statuses.toList(),
    if (owners.isNotEmpty) 'owners': owners.toList(),
    if (tags.isNotEmpty) 'tags': tags.toList(),
    if (missingPlugins) 'missingPlugins': true,
    if (missingMedia) 'missingMedia': true,
    if (noVersion) 'noVersion': true,
    if (toAdopt) 'toAdopt': true,
  };

  static TitleFilter fromJson(Map<String, Object?> json) {
    Set<String> strings(Object? list) => {...?(list as List?)?.cast<String>()};
    final modes = LibraryMode.values.asNameMap();
    // Level values were saved under 'tags' before the free tags of titles
    // took the word (#132); a map there is the level filter, a list the
    // filter of free tags.
    final legacy = json['tags'];
    final levels = json['levels'] ?? (legacy is Map ? legacy : null);
    return TitleFilter(
      levels: {
        for (final e in ((levels as Map?) ?? const {}).entries)
          e.key as String: strings(e.value),
      },
      libraries: {for (final id in strings(json['libraries'])) LibraryId(id)},
      modes: {for (final m in strings(json['modes'])) ?modes[m]},
      statuses: strings(json['statuses']),
      owners: {for (final id in strings(json['owners'])) MemberId(id)},
      tags: legacy is List ? strings(legacy) : const {},
      missingPlugins: json['missingPlugins'] == true,
      missingMedia: json['missingMedia'] == true,
      noVersion: json['noVersion'] == true,
      toAdopt: json['toAdopt'] == true,
    );
  }
}

/// A named search and filter combination (SPEC §5.2).
final class SavedView {
  const SavedView({
    required this.name,
    this.query = '',
    this.filter = const TitleFilter(),
  });

  final String name;
  final String query;
  final TitleFilter filter;

  Map<String, Object?> toJson() => {
    'name': name,
    'query': query,
    'filter': filter.toJson(),
  };

  static SavedView fromJson(Map<String, Object?> json) => SavedView(
    name: json['name'] as String,
    query: json['query'] as String? ?? '',
    filter: TitleFilter.fromJson((json['filter'] as Map? ?? const {}).cast()),
  );
}

/// Navigation state kept between sessions (SPEC §5.2).
final class NavigationSettings {
  const NavigationSettings({
    this.displayMode = DisplayMode.cards,
    this.query = '',
    this.filter = const TitleFilter(),
    this.savedViews = const [],
  });

  final DisplayMode displayMode;
  final String query;
  final TitleFilter filter;
  final List<SavedView> savedViews;

  NavigationSettings copyWith({
    DisplayMode? displayMode,
    String? query,
    TitleFilter? filter,
    List<SavedView>? savedViews,
  }) => NavigationSettings(
    displayMode: displayMode ?? this.displayMode,
    query: query ?? this.query,
    filter: filter ?? this.filter,
    savedViews: savedViews ?? this.savedViews,
  );

  Map<String, Object?> toJson() => {
    'displayMode': displayMode.name,
    'query': query,
    'filter': filter.toJson(),
    'savedViews': [for (final v in savedViews) v.toJson()],
  };

  static NavigationSettings fromJson(Map<String, Object?> json) =>
      NavigationSettings(
        displayMode:
            DisplayMode.values.asNameMap()[json['displayMode']] ??
            DisplayMode.cards,
        query: json['query'] as String? ?? '',
        filter: TitleFilter.fromJson(
          (json['filter'] as Map? ?? const {}).cast(),
        ),
        savedViews: [
          for (final v in json['savedViews'] as List? ?? const [])
            SavedView.fromJson((v as Map).cast()),
        ],
      );
}

/// Light, dark or system theme (SPEC §7.1).
enum ThemePreference { system, light, dark }

/// Accent color of the interface (SPEC §7.1).
enum AccentPreference { neutral, orange, yellow, teal, blue, violet }

/// What the window does when a project opens in REAPER (SPEC §5.1).
enum ProjectOpenAction { nothing, minimize, close }

/// Application settings (SPEC §5.1). Null paths mean "use the default".
final class AppSettings {
  AppSettings({
    required this.identity,
    List<LibraryEntry> libraries = const [],
    this.reaperExecutable,
    this.reaperResources,
    this.templatesFolder,
    this.theme = ThemePreference.system,
    this.accent = AccentPreference.neutral,
    this.textScale = 1.0,
    this.language = systemLanguage,
    this.navigation = const NavigationSettings(),
    this.showInTray = false,
    this.showTags = true,
    this.openAfterDuplicate = false,
    this.onProjectOpen = ProjectOpenAction.nothing,
    this.clientId,
  }) : libraries = List.unmodifiable(libraries);

  /// [language] value meaning "follow the system language".
  static const systemLanguage = 'system';

  static const schemaVersion = 1;

  final LocalIdentity identity;
  final List<LibraryEntry> libraries;
  final String? reaperExecutable;
  final String? reaperResources;

  /// Project templates folder (default: `ProjectTemplates` in the REAPER
  /// resource folder).
  final String? templatesFolder;

  final ThemePreference theme;
  final AccentPreference accent;

  /// Range of [textScale]; a stored value outside it is clamped on load.
  static const minTextScale = 0.75;
  static const maxTextScale = 1.5;

  /// Font size factor (1.0 = default).
  final double textScale;

  /// UI language code (e.g. `en`), or [systemLanguage].
  final String language;

  final NavigationSettings navigation;

  /// Whether the application lives in the system tray: closing the window
  /// then hides it.
  final bool showInTray;

  /// Whether the free tags of a title are shown on its card, in the list
  /// and in the tree (SPEC §5.9).
  final bool showTags;

  /// Whether the version created by a duplicate opens in REAPER right
  /// after (SPEC §5.4); the last choice of the new version dialog.
  final bool openAfterDuplicate;

  /// Window behavior when a project opens in REAPER.
  final ProjectOpenAction onProjectOpen;

  /// Identifier (ULID) of this installation, naming its folder in
  /// `.collab/` (SPEC §5.1); null until a collab library needs it.
  final String? clientId;

  /// Copy with the given values. Paths are kept when omitted and reset to
  /// the default when passed as null.
  AppSettings copyWith({
    LocalIdentity? identity,
    List<LibraryEntry>? libraries,
    Object? reaperExecutable = _keep,
    Object? reaperResources = _keep,
    Object? templatesFolder = _keep,
    ThemePreference? theme,
    AccentPreference? accent,
    double? textScale,
    String? language,
    NavigationSettings? navigation,
    bool? showInTray,
    bool? showTags,
    bool? openAfterDuplicate,
    ProjectOpenAction? onProjectOpen,
    String? clientId,
  }) => AppSettings(
    identity: identity ?? this.identity,
    libraries: libraries ?? this.libraries,
    reaperExecutable: _path(reaperExecutable, this.reaperExecutable),
    reaperResources: _path(reaperResources, this.reaperResources),
    templatesFolder: _path(templatesFolder, this.templatesFolder),
    theme: theme ?? this.theme,
    accent: accent ?? this.accent,
    textScale: textScale ?? this.textScale,
    language: language ?? this.language,
    navigation: navigation ?? this.navigation,
    showInTray: showInTray ?? this.showInTray,
    showTags: showTags ?? this.showTags,
    openAfterDuplicate: openAfterDuplicate ?? this.openAfterDuplicate,
    onProjectOpen: onProjectOpen ?? this.onProjectOpen,
    clientId: clientId ?? this.clientId,
  );

  static const _keep = Object();

  static String? _path(Object? value, String? current) =>
      identical(value, _keep) ? current : value as String?;

  /// The configured library [id], or null.
  LibraryEntry? library(LibraryId id) =>
      libraries.where((l) => l.id == id).firstOrNull;

  /// The library having a folder that is, contains or is inside one of
  /// [folders] (SPEC §3.0), or null.
  LibraryEntry? overlapping(Iterable<String> folders) {
    for (final other in libraries) {
      for (final a in folders) {
        for (final b in other.roots) {
          if (p.equals(a, b) || p.isWithin(a, b) || p.isWithin(b, a)) {
            return other;
          }
        }
      }
    }
    return null;
  }

  /// Adds [entry]. Throws [ArgumentError] if the id is already configured or
  /// if one of its folders is, contains or is inside a folder of another
  /// library (SPEC §3.0).
  AppSettings addLibrary(LibraryEntry entry) {
    if (libraries.any((l) => l.id == entry.id)) {
      throw ArgumentError('Library ${entry.id} is already configured');
    }
    final clash = overlapping(entry.roots);
    if (clash != null) {
      throw ArgumentError('Folder overlaps library "${clash.displayName}"');
    }
    return copyWith(libraries: [...libraries, entry]);
  }

  AppSettings removeLibrary(LibraryId id) {
    // A removed library is dropped from the filter and the saved views.
    TitleFilter without(TitleFilter f) =>
        f.copyWith(libraries: {...f.libraries}..remove(id));
    return copyWith(
      libraries: [...libraries.where((l) => l.id != id)],
      navigation: navigation.copyWith(
        filter: without(navigation.filter),
        savedViews: [
          for (final v in navigation.savedViews)
            SavedView(name: v.name, query: v.query, filter: without(v.filter)),
        ],
      ),
    );
  }

  Map<String, Object?> toJson() => {
    'schemaVersion': schemaVersion,
    'identity': identity.toJson(),
    'libraries': [for (final l in libraries) l.toJson()],
    'reaperExecutable': ?reaperExecutable,
    'reaperResources': ?reaperResources,
    'templatesFolder': ?templatesFolder,
    'theme': theme.name,
    'accent': accent.name,
    'textScale': textScale,
    'language': language,
    'navigation': navigation.toJson(),
    'showInTray': showInTray,
    'showTags': showTags,
    'openAfterDuplicate': openAfterDuplicate,
    'onProjectOpen': onProjectOpen.name,
    'clientId': ?clientId,
  };

  static AppSettings fromJson(Map<String, Object?> json) {
    final version = json['schemaVersion'];
    if (version != schemaVersion) {
      throw FormatException('Unsupported settings schema: $version');
    }
    return AppSettings(
      identity: LocalIdentity.fromJson((json['identity'] as Map).cast()),
      libraries: [
        for (final l in json['libraries'] as List)
          LibraryEntry.fromJson((l as Map).cast()),
      ],
      reaperExecutable: json['reaperExecutable'] as String?,
      reaperResources: json['reaperResources'] as String?,
      templatesFolder: json['templatesFolder'] as String?,
      theme:
          ThemePreference.values.asNameMap()[json['theme']] ??
          ThemePreference.system,
      accent:
          AccentPreference.values.asNameMap()[json['accent']] ??
          AccentPreference.neutral,
      textScale: ((json['textScale'] as num?)?.toDouble() ?? 1.0).clamp(
        minTextScale,
        maxTextScale,
      ),
      language: json['language'] as String? ?? systemLanguage,
      navigation: NavigationSettings.fromJson(
        (json['navigation'] as Map? ?? const {}).cast(),
      ),
      showInTray: json['showInTray'] as bool? ?? false,
      showTags: json['showTags'] as bool? ?? true,
      openAfterDuplicate: json['openAfterDuplicate'] as bool? ?? false,
      onProjectOpen:
          ProjectOpenAction.values.asNameMap()[json['onProjectOpen']] ??
          ProjectOpenAction.nothing,
      clientId: json['clientId'] as String?,
    );
  }
}

/// The settings file was written by a newer version of the application.
final class SettingsNewerException implements Exception {
  const SettingsNewerException(this.path, this.version);

  final String path;
  final int version;

  @override
  String toString() => 'Settings $path come from a newer version: $version';
}

/// The settings file cannot be loaded (not JSON, wrong shape, missing or
/// other schema version).
final class SettingsUnreadableException implements Exception {
  const SettingsUnreadableException(this.path, this.cause);

  final String path;
  final Object cause;

  @override
  String toString() => 'Settings $path are unreadable: $cause';
}

/// Persists [AppSettings] as JSON in [path] (app support folder, provided by
/// the app).
final class SettingsFile {
  const SettingsFile(this.path);

  final String path;

  /// Loads the settings. On first launch (no file), creates them with a new
  /// local identity named after the OS user, and saves them.
  ///
  /// Throws [SettingsNewerException] for a file written by a newer version,
  /// [SettingsUnreadableException] for any other file that cannot be loaded.
  /// The file is never modified in these cases.
  Future<AppSettings> load() async {
    final file = File(path);
    // An empty file (portable mode marker) is a first launch.
    if (await file.exists() && await file.length() > 0) {
      try {
        final json = (jsonDecode(await file.readAsString()) as Map)
            .cast<String, Object?>();
        final version = json['schemaVersion'];
        if (version is int && version > AppSettings.schemaVersion) {
          throw SettingsNewerException(path, version);
        }
        return AppSettings.fromJson(json);
      } on SettingsNewerException {
        rethrow;
      } catch (e) {
        throw SettingsUnreadableException(path, e);
      }
    }
    final settings = AppSettings(
      identity: LocalIdentity(MemberId.generate(), _osUserName()),
    );
    await save(settings);
    return settings;
  }

  /// Renames the file to `settings.json.broken-<yyyyMMdd-HHmmss>` and returns
  /// the new path, so that the next [load] starts from new settings.
  Future<String> setAside() async {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${n.year}${two(n.month)}${two(n.day)}-'
        '${two(n.hour)}${two(n.minute)}${two(n.second)}';
    final target = '$path.broken-$stamp';
    await File(path).rename(target);
    return target;
  }

  /// Saves [settings] atomically (temporary file, then rename).
  Future<void> save(AppSettings settings) async {
    final text = const JsonEncoder.withIndent('  ').convert(settings.toJson());
    await File(path).parent.create(recursive: true);
    final tmp = File('$path.tmp');
    await tmp.writeAsString('$text\n', flush: true);
    await tmp.rename(path);
  }

  static String _osUserName() {
    final env = Platform.environment;
    final name = env['USERNAME'] ?? env['USER'] ?? '';
    return name.isEmpty ? 'Me' : name;
  }
}
