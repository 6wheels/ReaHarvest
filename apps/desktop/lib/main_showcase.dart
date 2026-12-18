// UI showcase: every real component of the app on static data, with the
// real theme. No I/O: run with
// `flutter run -d windows -t lib/main_showcase.dart`.
import 'package:material_ui/material_ui.dart' hide Title;
import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:reaharvest_domain/reaharvest_domain.dart';
import 'package:reaharvest_index/reaharvest_index.dart' show LibraryStatistics;
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:reaharvest_reaper/reaharvest_reaper.dart';
import 'package:reaharvest_repository/reaharvest_repository.dart'
    show FixVersion;
import 'package:window_manager/window_manager.dart';

import 'app_window.dart';
import 'l10n/app_localizations.dart';
import 'showcase_tokens.dart';
import 'state/navigation.dart';
import 'state/providers.dart';
import 'state/reaper.dart';
import 'state/tasks.dart';
import 'theme/app_theme.dart';
import 'ui/shell/aurora.dart';
import 'ui/kit/kit.dart';
import 'ui/library_setup/known_values_editor.dart';
import 'ui/library_setup/library_choice.dart';
import 'ui/library/library_search_field.dart';
import 'ui/library/overview.dart';
import 'ui/common/path_row.dart';
import 'ui/common/form_row.dart';
import 'ui/shell/progress_popup.dart';
import 'ui/shell/cancel_task_dialog.dart';
import 'ui/shell/foreground_task_host.dart';
import 'ui/shell/foreground_lock.dart';
import 'ui/statistics/statistics_view.dart';
import 'ui/shell/status_trail.dart';
import 'ui/shell/studio_title_bar.dart';
import 'ui/shell/tasks_zone.dart';
import 'ui/title_detail/move_dialog.dart';
import 'ui/title_detail/version_action_row.dart';
import 'ui/title_detail/version_heading.dart';
import 'ui/library/title_card.dart';
import 'ui/library/title_tree.dart';
import 'ui/library/title_list.dart';
import 'ui/versions/keep_versions_dialog.dart';
import 'ui/versions/unsorted_list.dart';
import 'ui/to_sort/choice.dart';
import 'ui/to_sort/candidate_card.dart';
import 'ui/to_sort/outside_file.dart';
import 'ui/to_sort/to_sort_item.dart';
import 'ui/to_sort/version_fields.dart';

/// Heights of the controls bar and of the accent presets bar, width of the
/// sliders of the controls.
const _controlsHeight = 56.0;
const _presetsHeight = 40.0;
const _sliderWidth = 180.0;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The window frame of the application: its own title bar and buttons.
  // Shown by the runner with the first frame.
  appWindow
    ?..titleBarStyle = TitleBarStyle.hidden
    ..isWindowControlButtonsVisible = true;
  // Providers read by the overview and the card actions, served from the
  // mock data below: nothing is read from or written to the disk, and REAPER
  // is never found.
  runApp(
    ProviderScope(overrides: showcaseOverrides(), child: const UiShowcaseApp()),
  );
}

/// The LOADING switch of the controls bar, for the tests.
@visibleForTesting
const showcaseLoadingKey = ValueKey('showcase-loading');

/// The providers served from the mock data, shared with the golden tests.
@visibleForTesting
List<Override> showcaseOverrides() => [
  settingsProvider.overrideWith(_ShowcaseSettings.new),
  titlesProvider.overrideWithValue(_titles),
  visibleTitlesProvider.overrideWithValue(_titles),
  indexedLibrariesProvider.overrideWithValue({_library: _libraryModel}),
  pluginCacheProvider.overrideWith(
    (ref) async => PluginCache.parse(vstIni: const [], jsIni: null),
  ),
  reaperExecutableProvider.overrideWith((ref) async => null),
  tasksProvider.overrideWith(_ShowcaseTasks.new),
];

/// Statuses of the "To sort" specimens.
const _showcaseStatuses = {
  'idea': 'Idea',
  'writing': 'Writing',
  'recording': 'Recording',
  'mixing': 'Mixing',
  'done': 'Done',
};

/// Members of the "To sort" specimens.
const _showcaseMembers = [
  Member(MemberId('alice'), 'Alice'),
  Member(MemberId('bob'), 'Bob'),
];

/// Ids of the sections, in display order: one golden image set per id.
@visibleForTesting
const showcaseSectionIds = [
  'title_card',
  'library_views',
  'overview',
  'status_trail',
  'lights_progress',
  'buttons',
  'tokens',
  'tags_menus',
  'notifications',
  'foreground_popup',
  'forms',
  'to_sort',
  'issues',
  'statistics',
  'title_detail',
  'chrome',
  'brand',
];

/// Key of the section built alone (see [UiShowcaseApp.section]).
@visibleForTesting
const showcaseSectionKey = Key('showcase-section');

/// Settings kept in memory only.
class _ShowcaseSettings extends SettingsNotifier {
  @override
  AppSettings build() =>
      AppSettings(identity: const LocalIdentity(MemberId('me'), 'Sam'));

  @override
  Future<void> persist(AppSettings settings) async {}
}

/// Tasks in every state, for the tasks zone. Cancel and "Clear finished"
/// work on them; nothing runs.
class _ShowcaseTasks extends TasksNotifier {
  @override
  List<BackgroundTask> build() => [
    BackgroundTask(
      id: 1,
      label: (l10n) => l10n.taskScan('Band'),
      state: TaskState.done,
    ),
    BackgroundTask(
      id: 2,
      label: (l10n) => l10n.taskMove('Old/Loose.rpp'),
      state: TaskState.failed,
      error: 'The target folder already exists.',
    ),
    BackgroundTask(
      id: 3,
      label: (l10n) => l10n.taskFix(2),
      state: TaskState.done,
      report: const Report({
        ReportKind.corrupted: [
          ReportItem('Slow Tide/broken.rpp', 'bad header'),
        ],
      }),
    ),
    BackgroundTask(
      id: 4,
      label: (l10n) => l10n.taskUndoFix,
      state: TaskState.cancelled,
    ),
    BackgroundTask(
      id: 5,
      label: (l10n) => l10n.taskScan('Archive'),
      state: TaskState.queued,
    ),
    BackgroundTask(
      id: 6,
      label: (l10n) => l10n.taskFix(3),
      progress: 0.42,
      step: (l10n) => l10n.taskStepFix(2, 3, 'Artist/Album/Song'),
      detail: (l10n) => l10n.taskDetailOperations(17, 40),
    ),
  ];
}

/// Size of a title card in the library grid (see `library_page.dart`).
const _cardSize = 264.0;

class UiShowcaseApp extends StatefulWidget {
  /// With a [section] id, only that section is built, without the controls,
  /// in the given [themeMode] and [accent]: what the golden tests draw.
  const UiShowcaseApp({
    super.key,
    this.section,
    this.themeMode = ThemeMode.dark,
    this.accent = AccentPreference.neutral,
  });

  final String? section;
  final ThemeMode themeMode;
  final AccentPreference accent;

  @override
  State<UiShowcaseApp> createState() => _UiShowcaseAppState();
}

class _UiShowcaseAppState extends State<UiShowcaseApp> {
  late ThemeMode _themeMode = widget.themeMode;
  Locale _locale = const Locale('en');
  // Values that change often (slider drags): each one is read by a few
  // widgets, which listen to it, so that a tick rebuilds only these.
  final _progress = ValueNotifier(0.65);
  final _loading = ValueNotifier(true);
  final _slider = ValueNotifier(0.5);
  bool _switch = true;
  int _segment = 1;

  /// Accent picked in the settings bar.
  late AccentPreference _accent = widget.accent;

  /// Interface size (text scale of the settings, 75 to 150 %).
  double _scale = 1;

  /// Light of the "select all" specimen: none, some, all.
  bool? _all = false;

  // Local state of the interactive specimens.
  bool _checked = true;
  bool _filterActive = true;
  String _choice = 'b';
  String _row = 'a';
  LibraryChoiceKind? _libraryChoice;
  String? _owner;
  final _levelController = TextEditingController(text: 'Sample');
  final _emptyLevelController = TextEditingController();
  final _compactController = TextEditingController();
  final _searchFocus = FocusNode();
  List<KnownValue> _knownValues = const [
    KnownValue('Sample Artist', [KnownValue('Album 1'), KnownValue('Album 2')]),
    KnownValue('Other Artist', [KnownValue('Live Sessions')]),
  ];

  @override
  void reassemble() {
    super.reassemble();
    // Hot reload: the themes are cached, rebuild them with the new tokens.
    clearThemeCache();
  }

  @override
  void dispose() {
    _progress.dispose();
    _loading.dispose();
    _slider.dispose();
    _levelController.dispose();
    _emptyLevelController.dispose();
    _compactController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    // The tasks zone opens its reports over the pages.
    navigatorKey: appNavigatorKey,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(_scale)),
      child: child!,
    ),
    themeMode: _themeMode,
    theme: buildTheme(Brightness.light, accent: _accent),
    darkTheme: buildTheme(Brightness.dark, accent: _accent),
    themeAnimationDuration: Motion.medium,
    locale: _locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Builder(
      builder: (context) => widget.section != null
          ? _alone(context, widget.section!)
          : Scaffold(
              appBar: _windowBar(context),
              // Every section built at once: the showcase is fixed, so its
              // scroll extent is exact.
              body: Builder(
                builder: (context) {
                  final sections = _sections(context);
                  // LOADING off stills the lights of the real components too
                  // (the tasks zone): a `Led` honours "fewer animations".
                  return _Live(
                    _loading,
                    (loading) => MediaQuery(
                      data: MediaQuery.of(context)
                          .copyWith(disableAnimations: !loading),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(Space.l),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final section in sections)
                              _SectionView(section),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
    ),
  );

  /// One section alone, at its natural height, for the golden tests.
  Widget _alone(BuildContext context, String id) {
    final section = _sections(context).singleWhere((s) => s.id == id);
    assert(
      _sections(context).map((s) => s.id).join() == showcaseSectionIds.join(),
    );
    return Scaffold(
      body: OverflowBox(
        maxHeight: double.infinity,
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: showcaseSectionKey,
          child: ColoredBox(
            color: context.colors.background,
            child: Padding(
              padding: const EdgeInsets.all(Space.l),
              child: _SectionView(section),
            ),
          ),
        ),
      ),
    );
  }

  /// The title bar of the application above the showcase controls.
  PreferredSizeWidget _windowBar(BuildContext context) => PreferredSize(
    preferredSize: const Size.fromHeight(
      studioTitleBarHeight + _controlsHeight + _presetsHeight,
    ),
    child: Column(
      children: [
        const StudioTitleBar(location: 'UI showcase'),
        Expanded(
          child: ColoredBox(
            color: context.colors.surface,
            child: Column(
              children: [
                SizedBox(height: _controlsHeight, child: _controls(context)),
                SizedBox(height: _presetsHeight, child: _presets(context)),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  /// Title and controls of the showcase: loading, progress, size, language,
  /// theme.
  Widget _controls(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.m),
    child: Row(
      spacing: Space.s,
      children: [
        Expanded(
          child: Text(
            'ReaHarvest — UI showcase',
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        Text('LOADING', style: context.legend),
        _Live(
          _loading,
          (loading) => LightSwitch(
            key: showcaseLoadingKey,
            value: loading,
            onChanged: (v) => _loading.value = v,
          ),
        ),
        const SizedBox(width: Space.s),
        _Live(
          _progress,
          (progress) => Row(
            spacing: Space.s,
            children: [
              Text(
                'PROGRESS ${(progress * 100).round()}%',
                style: context.readout,
              ),
              SizedBox(
                width: _sliderWidth,
                child: Slider(
                  value: progress,
                  onChanged: (v) => _progress.value = v,
                ),
              ),
            ],
          ),
        ),
        Text('SIZE ${(_scale * 100).round()}%', style: context.readout),
        SizedBox(
          width: _sliderWidth,
          child: Slider(
            min: 0.75,
            max: 1.5,
            divisions: 15,
            value: _scale,
            onChanged: (v) => setState(() => _scale = v),
          ),
        ),
        TextButton(
          onPressed: () => setState(
            () => _locale = Locale(_locale.languageCode == 'en' ? 'fr' : 'en'),
          ),
          child: Text(_locale.languageCode.toUpperCase()),
        ),
        IconButton(
          tooltip: 'Light / dark',
          icon: Icon(
            _themeMode == ThemeMode.dark ? Icons.light_mode : Icons.dark_mode,
          ),
          onPressed: () => setState(() {
            _themeMode = _themeMode == ThemeMode.dark
                ? ThemeMode.light
                : ThemeMode.dark;
          }),
        ),
      ],
    ),
  );

  /// Accent settings: one preset per accent.
  Widget _presets(BuildContext context) {
    Widget preset(String label, AccentPreference value) => TextButton(
      onPressed: () => setState(() => _accent = value),
      child: Text(label),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.m),
      child: Row(
        children: [
          Text('ACCENT', style: context.legend),
          const SizedBox(width: Space.s),
          Container(
            width: IconSize.s,
            height: IconSize.s,
            decoration: BoxDecoration(
              color: context.colors.accent,
              borderRadius: BorderRadius.circular(Radii.xs),
            ),
          ),
          const SizedBox(width: Space.s),
          preset('Neutral', AccentPreference.neutral),
          preset('Orange', AccentPreference.orange),
          preset('Yellow', AccentPreference.yellow),
          preset('Teal', AccentPreference.teal),
          preset('Blue', AccentPreference.blue),
          preset('Violet', AccentPreference.violet),
          const SizedBox(width: Space.m),
          Text('ACCENT ${_accent.name.toUpperCase()}', style: context.readout),
        ],
      ),
    );
  }

  List<_Section> _sections(BuildContext context) {
    final c = context.colors;
    final light = Theme.of(context).brightness == Brightness.light;
    return [
      _Section(
        'title_card',
        'Title card — states',
        'Real TitleCard at its grid size (${_cardSize.round()} px). '
            'Hover is internal to the card: move the mouse over any card.',
        [
          _Specimen(
            'Nominal — full data',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_nominal),
          ),
          _Specimen(
            'Selected (shown in the overview)',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_nominal, selected: true),
          ),
          _Specimen(
            'Hover — move the mouse here',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_done),
          ),
          _Specimen(
            'Selected + versions to adopt',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_nominal, selected: true, toAdopt: 2),
          ),
          _Specimen(
            'Processing (scan / export) — not supported',
            width: _cardSize,
            height: _cardSize,
            child: const _Gap(
              'TitleCard has no busy or progress state. '
              'Scans and fixes only show in the tasks zone at the bottom.',
            ),
          ),
          _Specimen(
            'Alert — versions to adopt',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_nominal, toAdopt: 3),
          ),
          _Specimen(
            'Alert — status off the trail',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_customStatus),
          ),
          _Specimen(
            'Error — missing files / sync — not supported',
            width: _cardSize,
            height: _cardSize,
            child: const _Gap(
              'No input for missing files, missing plugins, unknown path '
              'or sync warnings: the card only takes `toAdopt`.',
            ),
          ),
          _Specimen(
            'Minimal — no tags, versions, tempo or status',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_minimal),
          ),
          _Specimen(
            'Minimal — one version without tempo',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_bare),
          ),
          _Specimen(
            'Overflow — long name, many tags, big counts',
            width: _cardSize,
            height: _cardSize,
            child: TitleCard(_overflow, toAdopt: 128, selected: true),
          ),
          _Specimen(
            'Overflow — narrow (200 px)',
            width: 200,
            height: 200,
            child: TitleCard(_overflow, toAdopt: 128),
          ),
        ],
      ),
      _Section(
        'library_views',
        'Library — list and tree',
        'Real TitleList and TitleTree on mock titles: level columns, '
            'figures aligned on the right, status trail, tags.',
        [
          _Specimen(
            'List',
            width: 1100,
            height: 280,
            child: TitleList(_viewTitles),
          ),
          _Specimen(
            'Tree',
            width: 1100,
            height: 340,
            child: TitleTree(_viewTitles),
          ),
          _Specimen(
            'Tags line — 1 to 6 tags, three widths',
            width: 480,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Space.s,
              children: [
                for (final width in [120.0, 220.0, 420.0])
                  SizedBox(width: width, child: TagLine(_overflow.tags)),
                const TagLine(['live']),
              ],
            ),
          ),
        ],
      ),
      _Section(
        'overview',
        'Overview',
        'Real Overview on mock providers, over cards to show the blur.',
        [
          _Specimen('Nominal', width: 960, child: _OverviewStage(_nominal.id)),
          _Specimen(
            'Alerts — missing plugin, duplicate, not adopted',
            width: 960,
            child: _OverviewStage(_alerts.id),
          ),
        ],
      ),
      _Section(
        'status_trail',
        'Status trail',
        'StatusTrail: hover a trail to reveal every label.',
        [
          for (final s in [null, ...Title.defaultStatuses])
            _Specimen('Status: ${s ?? 'none'}', child: StatusTrail(s)),
          const _Specimen(
            'Custom status (off the trail)',
            child: StatusTrail('waiting for the strings'),
          ),
          const _Specimen(
            'Large (title detail header)',
            child: StatusTrail('recording', large: true),
          ),
          _Specimen(
            'Over an aurora',
            child: SizedBox(
              height: 64,
              child: CustomPaint(
                painter: AuroraPainter(AuroraPalette.of('trail', light: light)),
                child: Padding(
                  padding: const EdgeInsets.all(Space.s + 2),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: StatusTrail('mixing', onDark: !light),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      _Section(
        'lights_progress',
        'Lights & progress',
        'Meters follow the PROGRESS slider; lights follow LOADING.',
        [
          _Live(
            _progress,
            (progress) => _Specimen(
              'Meter — ${(progress * 100).round()}%',
              child: Meter(progress),
            ),
          ),
          _Live(
            _progress,
            (progress) =>
                _Specimen('Meter — tall', child: Meter(progress, height: 18)),
          ),
          _Live(
            _loading,
            (loading) => _Specimen(
              'Meter — unknown progress',
              child: Meter(loading ? null : 0.3),
            ),
          ),
          _Live(
            _progress,
            (progress) => _Specimen(
              'StepProgress — step and detail',
              child: StepProgress(
                progress,
                step: 'Fix 2 of 3: Artist/Album/Song',
                detail: '${(progress * 40).round()} / 40 operations',
              ),
            ),
          ),
          _Live(
            _loading,
            (loading) => _Specimen(
              'StepProgress — unknown progress, step only',
              child: StepProgress(
                loading ? null : 0.3,
                step: 'Planning the media of fix 1 of 1: Artist/Song',
              ),
            ),
          ),
          _Live(
            _progress,
            (progress) => _Specimen(
              'StepProgress — without legend',
              child: StepProgress(progress),
            ),
          ),
          _Specimen(
            'Led — steady / pulse / blink',
            child: Column(
              spacing: Space.s,
              children: [
                for (final mode in LedMode.values)
                  Row(
                    spacing: Space.m,
                    children: [
                      SizedBox(
                        width: 60,
                        child: Text(
                          mode.name.toUpperCase(),
                          style: context.legend,
                        ),
                      ),
                      for (final color in [
                        c.accent,
                        c.ledGreen,
                        c.ledAmber,
                        c.ledRed,
                      ])
                        _Live(
                          _loading,
                          (loading) =>
                              Led(color, mode: loading ? mode : LedMode.steady),
                        ),
                      Led(c.accent, lit: false),
                    ],
                  ),
              ],
            ),
          ),
          _Live(
            _loading,
            (loading) => _Specimen(
              'Led — follows LOADING (pulse / steady)',
              child: Led(
                c.ledAmber,
                size: 10,
                mode: loading ? LedMode.pulse : LedMode.steady,
              ),
            ),
          ),
          _Live(
            _loading,
            (loading) => _Specimen(
              'BusyLight (shown while loading)',
              child: SizedBox(
                height: 40,
                child: loading
                    ? const BusyLight()
                    : const Center(child: Text('Loaded')),
              ),
            ),
          ),
        ],
      ),
      _Section(
        'buttons',
        'Buttons',
        'FilledButton is the lit console key of the theme.',
        [
          _Live(
            _loading,
            (loading) => _Specimen(
              'Filled (lit key) — BusyLabel follows LOADING',
              child: FilledButton(
                onPressed: () {},
                child: BusyLabel('Validate', busy: loading),
              ),
            ),
          ),
          _Specimen(
            'Filled — with icon / disabled',
            child: Row(
              spacing: Space.s,
              children: [
                FilledButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Open'),
                ),
                const FilledButton(onPressed: null, child: Text('Disabled')),
              ],
            ),
          ),
          _Specimen(
            'Outlined / Text / Icon',
            child: Row(
              spacing: Space.s,
              children: [
                OutlinedButton(onPressed: () {}, child: const Text('Choose…')),
                TextButton(onPressed: () {}, child: const Text('Cancel')),
                IconButton(
                  onPressed: () {},
                  tooltip: 'Reset',
                  icon: const Icon(Icons.restart_alt_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
      _Section(
        'tokens',
        'Tokens',
        'Style scales and the accents of both themes side by side. '
            'Pick an accent in the bar: the matrix always shows all six.',
        [
          const _Specimen('Type scale', child: TypeScaleSpecimen()),
          const _Specimen('Alpha levels', child: AlphaSpecimen()),
          const _Specimen('Icon sizes', child: IconSizeSpecimen()),
          const _Specimen(
            'Accents — name, hex, luminance, contrast',
            width: 960,
            child: AccentMatrix(),
          ),
        ],
      ),
      _Section('tags_menus', 'Tags, legends & menus', '', [
        _Specimen(
          'Pill — status / alert tag, removable tag',
          child: Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: [
              Pill('Mixing', color: c.accent),
              Pill('Missing plugins', color: c.ledAmber),
              Pill('Not adopted', color: c.muted),
              Pill('Corrupted', color: c.ledRed),
              Pill('Done', color: c.ledGreen),
              SizedBox(
                width: 120,
                child: Pill(
                  'A very long status that gets truncated',
                  color: c.accent,
                ),
              ),
              Pill(
                'First album',
                uppercase: false,
                deleteTooltip: 'Remove "First album"',
                onDeleted: () {},
              ),
            ],
          ),
        ),
        _Specimen(
          'Filter switch (filter bar) — click to toggle',
          child: Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: [
              Pill(
                'Status',
                icon: Icons.flag_outlined,
                menuOpen: false,
                active: _filterActive,
                count: _filterActive ? 2 : null,
                onPressed: () => setState(() => _filterActive = !_filterActive),
              ),
              Pill('To sort', count: 14, onPressed: () {}),
              Pill('Artist', onPressed: () {}),
            ],
          ),
        ),
        _Specimen(
          'LightSwitch — on, off, disabled',
          child: Row(
            spacing: Space.m,
            children: [
              LightSwitch(
                value: _switch,
                onChanged: (v) => setState(() => _switch = v),
              ),
              const LightSwitch(value: false, onChanged: null),
              const LightSwitch(value: true, onChanged: null),
            ],
          ),
        ),
        _Specimen(
          'Slider and SegmentedButton (theme) — and Tooltip: hover',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Live(
                _slider,
                (value) =>
                    Slider(value: value, onChanged: (v) => _slider.value = v),
              ),
              const Slider(value: 0.3, onChanged: null),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('System')),
                  ButtonSegment(value: 1, label: Text('Light')),
                  ButtonSegment(value: 2, label: Text('Dark')),
                  ButtonSegment(value: 3, label: Text('Off'), enabled: false),
                ],
                selected: {_segment},
                onSelectionChanged: (s) => setState(() => _segment = s.first),
              ),
              const SizedBox(height: Space.s),
              const Tooltip(
                message: 'The theme of the tooltips',
                child: Text('Hover this text'),
              ),
            ],
          ),
        ),
        _Live(
          _loading,
          (loading) => _Specimen(
            'DisclosureTile — report sections (error blinks)',
            child: Column(
              children: [
                for (final (level, led, open) in [
                  (
                    'Error',
                    Led(
                      c.ledRed,
                      mode: loading ? LedMode.blink : LedMode.steady,
                    ),
                    true,
                  ),
                  ('Warning', Led(c.ledAmber), true),
                  ('Skipped', Led(c.muted, lit: false), false),
                  ('Done', Led(c.ledGreen), false),
                ])
                  DisclosureTile(
                    initiallyExpanded: open,
                    leading: SizedBox(
                      width: IconSize.l,
                      child: Center(child: led),
                    ),
                    title: Text('$level section · 2'),
                    children: const [Text('First item'), Text('Second item')],
                  ),
              ],
            ),
          ),
        ),
        const _Specimen(
          'Surface.panel — plain, raised (panel / menu)',
          child: Column(
            spacing: Space.m,
            children: [
              Surface.panel(
                child: Padding(
                  padding: EdgeInsets.all(Space.s),
                  child: Text('Plain panel'),
                ),
              ),
              Surface.panel(
                elevation: Elevation.menu,
                child: Padding(
                  padding: EdgeInsets.all(Space.s),
                  child: Text('Raised panel'),
                ),
              ),
            ],
          ),
        ),
        _Specimen(
          'ChoiceRow and CheckRow — choice among several, on / off, disabled',
          child: Column(
            children: [
              CheckRow(
                value: _switch,
                label: 'Show in the tray',
                onChanged: (v) => setState(() => _switch = v),
              ),
              ChoiceRow(
                selected: _row == 'a',
                label: 'Blank project',
                hint: 'An empty project',
                onTap: () => setState(() => _row = 'a'),
              ),
              ChoiceRow(
                selected: _row == 'b',
                label: 'From a template',
                hint: 'A project template',
                trailing: SizedBox(
                  width: 120,
                  child: Dropdown(
                    enabled: _row == 'b',
                    value: _choice,
                    options: const {'a': 'Artist', 'b': 'Album'},
                    onChanged: (v) => setState(() => _choice = v),
                  ),
                ),
                onTap: () => setState(() => _row = 'b'),
              ),
              const ChoiceRow(
                selected: false,
                label: 'Duplicate',
                hint: 'Not available',
                onTap: null,
              ),
            ],
          ),
        ),
        _Specimen(
          'PressableSurface — idle, selected, disabled (hover, press: try)',
          child: Column(
            spacing: Space.s,
            children: [
              for (final (label, onTap, selected) in [
                ('IDLE', () {}, false),
                ('SELECTED', () {}, true),
                ('DISABLED', null, false),
              ])
                PressableSurface(
                  onTap: onTap,
                  selected: selected,
                  color: c.surface,
                  side: BorderSide(color: c.border),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.s),
                    child: Row(
                      children: [
                        Container(
                          width: Space.xxs,
                          height: Space.m,
                          color: selected ? c.accent : c.muted,
                        ),
                        const SizedBox(width: Space.s),
                        Text(label, style: context.legend),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const _Specimen(
          'SectionLabel / MenuLegend',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [SectionLabel('Versions'), MenuLegend('Sort by')],
          ),
        ),
        _Specimen(
          'LightCheckbox — select all: none, some, all',
          child: Row(
            children: [
              LightCheckbox(
                value: _all,
                tooltip: 'Select all',
                onPressed: () => setState(
                  () => _all = switch (_all) {
                    false => null,
                    null => true,
                    true => false,
                  },
                ),
              ),
              const SizedBox(width: Space.s),
              Text(switch (_all) {
                false => 'None selected',
                null => 'Some selected',
                true => 'All selected',
              }),
            ],
          ),
        ),
        _Specimen(
          'Menu with ChoiceLight — click to open',
          child: MenuAnchor(
            menuChildren: [
              const MenuLegend('Sort by'),
              for (final (i, label) in ['Name', 'Date', 'Tempo'].indexed)
                MenuItemButton(
                  leadingIcon: ChoiceLight(checked: i == 1),
                  child: Text(label),
                ),
              MenuItemButton(
                leadingIcon: ChoiceLight(checked: _checked),
                closeOnActivate: false,
                onPressed: () => setState(() => _checked = !_checked),
                child: const Text('Show hidden'),
              ),
            ],
            builder: (context, controller, _) => OutlinedButton(
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              child: const Text('Open menu'),
            ),
          ),
        ),
      ]),
      _Section(
        'notifications',
        'Notifications',
        'Real TasksZone on mock tasks in every state: click TASKS to unfold, '
            'Escape folds it in the app.',
        [const _Specimen('TasksZone', width: 900, child: TasksZone())],
      ),
      _Section(
        'foreground_popup',
        'Foreground task',
        'The popup of a sensitive action, its cancel confirmation, and the '
            'glass pane that covers the tasks zone while it runs.',
        [
          _Specimen(
            'Running',
            width: 420,
            child: ProgressPopup(
              BackgroundTask(
                id: 1,
                label: (l10n) => l10n.taskFix(2),
                progress: 0.5,
                step: (l10n) => l10n.taskStepCheck,
              ),
              onCancel: () {},
            ),
          ),
          _Specimen(
            'Waiting for the library',
            width: 420,
            child: ProgressPopup(
              BackgroundTask(
                id: 2,
                label: (l10n) => l10n.taskFix(1),
                state: TaskState.queued,
              ),
              onCancel: () {},
            ),
          ),
          const _Specimen(
            'Cancel confirmation',
            width: 420,
            child: CancelTaskDialog(),
          ),
          const _Specimen(
            'Glass pane over the tasks zone',
            width: 900,
            child: _LockedZone(),
          ),
        ],
      ),
      _Section(
        'forms',
        'Forms',
        'Fields, drop-downs and buttons share one height.',
        [
          _Specimen(
            'Heights side by side',
            width: 660,
            child: Row(
              spacing: Space.s,
              children: [
                const Expanded(
                  child: TextField(
                    decoration: InputDecoration(
                      hintText: 'Search',
                      prefixIcon: Icon(Icons.search_rounded, size: 16),
                    ),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: Dropdown(
                    value: _choice,
                    options: const {'a': 'Artist', 'b': 'Album', 'c': 'Title'},
                    onChanged: (v) => setState(() => _choice = v),
                  ),
                ),
                SizedBox(
                  width: 160,
                  child: LevelField(
                    label: 'Artist',
                    controller: _levelController,
                    options: () => const ['Sample Artist', 'Other Artist'],
                    error: null,
                    dense: true,
                    onChanged: () {},
                  ),
                ),
                FilledButton(onPressed: () {}, child: const Text('Adopt')),
                OutlinedButton(onPressed: () {}, child: const Text('Choose…')),
                TextButton(onPressed: () {}, child: const Text('Cancel')),
              ],
            ),
          ),
          _Specimen(
            'Dropdown — with label (keyboard focus) / empty',
            width: 480,
            child: Row(
              spacing: Space.s,
              children: [
                Expanded(
                  child: Dropdown(
                    label: 'Owner',
                    autofocus: true,
                    value: _owner ?? 'sam',
                    options: const {'sam': 'Sam', 'alex': 'Alex'},
                    onChanged: (v) => setState(() => _owner = v),
                  ),
                ),
                Expanded(
                  child: Dropdown<String>(
                    label: 'Template',
                    value: null,
                    options: const {'empty': 'Empty project'},
                    onChanged: (_) {},
                  ),
                ),
              ],
            ),
          ),
          _Specimen(
            'FormRow + text field',
            width: 480,
            child: const FormRow(label: 'Name', child: TextField()),
          ),
          _Specimen(
            'PathRow — value / placeholder',
            width: 480,
            child: Column(
              children: [
                PathRow(
                  label: 'Library',
                  value: r'C:\Music\Projects\A very long path\to the library',
                  placeholder: 'Not set',
                  onChoose: () {},
                  onReset: () {},
                ),
                PathRow(
                  label: 'REAPER',
                  value: null,
                  placeholder: 'Not set',
                  onChoose: () {},
                ),
              ],
            ),
          ),
          _Specimen(
            'LibraryChoice — first-run step, "Join" disabled until M2',
            child: LibraryChoice(
              value: _libraryChoice,
              onChanged: (v) => setState(() => _libraryChoice = v),
            ),
          ),
          _Specimen(
            'Choice (fix dialog)',
            width: 480,
            child: Choice(
              label: 'Level',
              value: _choice,
              options: const {'a': 'Artist', 'b': 'Album', 'c': 'Title'},
              onChanged: (v) => setState(() => _choice = v),
            ),
          ),
          _Specimen(
            'LevelField — new value / compact (tag) / error',
            width: 480,
            child: Column(
              spacing: Space.m,
              children: [
                LevelField(
                  label: 'Artist',
                  controller: _levelController,
                  options: () => const ['Sample Artist', 'Other Artist'],
                  error: null,
                  newValueHint: 'This level will be created',
                  onChanged: () {},
                ),
                SizedBox(
                  width: 160,
                  child: LevelField(
                    label: 'Add a tag',
                    controller: _compactController,
                    options: () => const ['live', 'mix'],
                    error: null,
                    compact: true,
                    onChanged: () {},
                  ),
                ),
                LevelField(
                  label: 'Album',
                  hint: 'Album name',
                  controller: _emptyLevelController,
                  options: () => const [],
                  error: 'Invalid folder name',
                  onChanged: () {},
                ),
              ],
            ),
          ),
          _Specimen(
            'KnownValuesEditor',
            width: 480,
            child: KnownValuesEditor(
              layout: Layout.classic(),
              values: _knownValues,
              used: const {'Sample Artist/Album 1'},
              onChanged: (v) => setState(() => _knownValues = v),
            ),
          ),
        ],
      ),
      _Section('to_sort', 'To sort & previews', '', [
        _Specimen(
          'CandidateCard — composed moves, versions, same status, Force',
          width: 680,
          child: const _CandidateCardSpecimen(),
        ),
        _Specimen(
          'CandidateCard — attach, one status per version, errors',
          width: 680,
          child: CandidateCard(
            title: 'Copper Sky',
            subtitle: 'Sample Artist/Album 1',
            issues: const ['Versions of another title, moved by hand · 1'],
            fix: 'Attach the versions to the title Sample Artist/Album 2/Copper Sky',
            statuses: _showcaseStatuses,
            onSameStatus: (_) {},
            force: true,
            onForce: (_) {},
            selected: false,
            onSelected: (_) {},
            versions: [
              VersionFields(
                project: 'take/take.rpp',
                version: const FixVersion(
                  'Sample Artist/Album 1/Copper Sky/take/take.rpp',
                  folder: 'Assets',
                  label: '',
                  status: 'recording',
                ),
                statuses: _showcaseStatuses,
                onChanged: (_) {},
              ),
            ],
          ),
        ),
        _Specimen(
          'OutsideFile — attach to a title / Item without action',
          width: 680,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel('Files outside any title · 2'),
              OutsideFile(
                path: 'Sample Artist/cover.jpg',
                titles: const [
                  'Sample Artist/Album 1/Copper Sky',
                  'Sample Artist/Album 1/Paper Boats',
                ],
                onAttach: (_) {},
              ),
              OutsideFile(
                path: 'Old/.node.json',
                library: 'Archive',
                titles: const ['Sample Artist/Album 1/Copper Sky'],
                onAttach: (_) {},
              ),
              const SizedBox(height: Space.m),
              const SectionLabel('Unreadable files · 1'),
              const Item(title: 'broken.rpp', subtitle: 'Slow Tide'),
            ],
          ),
        ),
      ]),
      _Section(
        'issues',
        'Issues of a version and of a title',
        'IssueList in the version pane, IssueLine in the title header.',
        [
          _Specimen(
            'IssueList — kinds with details, hints and the two fixes',
            width: 560,
            child: IssueList(
              'Issues',
              const [
                IssueEntry(
                  'Media outside the version folder',
                  details: ['../shared/kick.wav', 'audio-files/snare.wav'],
                ),
                IssueEntry(
                  'Record path other than Media',
                  details: ['audio-files'],
                ),
                IssueEntry(
                  'Render target outside Renders',
                  details: ['D:/Export/Renders'],
                ),
                IssueEntry(
                  'Missing media',
                  details: ['vocals-take3.wav'],
                  hint:
                      'Files not found: locate them from REAPER, or restore '
                      'them.',
                ),
              ],
              actions: [
                IssueAction(
                  'Organize the media of this version…',
                  Icons.drive_file_move_outlined,
                  () {},
                ),
                IssueAction('Render into Renders', Icons.output_rounded, () {}),
              ],
            ),
          ),
          _Specimen(
            'IssueList — an issue without fix',
            width: 560,
            child: IssueList('Issues', const [
              IssueEntry(
                'Media outside the library',
                details: ['C:/Samples/loop.wav'],
                hint:
                    'Files outside the library: copy them into the Media '
                    'folder of the version from REAPER.',
              ),
            ]),
          ),
          _Specimen(
            'IssueLine — title issues with the link to To sort',
            width: 640,
            child: IssueLine(
              labels: const [
                'Project outside a version folder',
                'Member subfolder',
              ],
              openLabel: 'Open To sort',
              onOpen: () {},
            ),
          ),
        ],
      ),
      _Section(
        'statistics',
        'Statistics',
        'The sections of the statistics page, over the mock titles.',
        [
          _Specimen(
            'StatisticsView — all libraries',
            width: 720,
            height: 1440,
            child: StatisticsView(
              stats: LibraryStatistics(
                _viewTitles,
                filesOf: (_) => const [],
                isMissing: (_) => true,
              ),
              libraries: const {
                _library: (name: 'Showcase', mode: LibraryMode.local),
              },
              onOpenTitle: (_) {},
              onMissingPlugins: _ignore,
            ),
          ),
        ],
      ),
      _Section(
        'title_detail',
        'Title detail',
        'The heading and actions of the version pane, the move and keep-only '
            'dialogs.',
        [
          _Specimen(
            'VersionHeading + VersionActionRow — adopted version',
            width: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Space.s,
              children: [
                VersionHeading(label: 'take 1', onEdit: () {}, onOpen: () {}),
                VersionActionRow(
                  status: 'mixing',
                  onDuplicate: () {},
                  onStatus: (_) {},
                  onBackup: () {},
                  onTrash: () {},
                  onKeepOnly: () {},
                ),
              ],
            ),
          ),
          _Specimen(
            'VersionHeading + VersionActionRow — version not adopted',
            width: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Space.s,
              children: [
                VersionHeading(
                  label: 'Slow Tide v4/Slow Tide v4.rpp',
                  italic: true,
                  notAdopted: true,
                  onOpen: () {},
                ),
                VersionActionRow(
                  status: null,
                  onStatus: (_) {},
                  onTrash: () {},
                ),
              ],
            ),
          ),
          _Specimen(
            'MoveTitleDialog — current position, new values',
            width: 480,
            child: MoveTitleDialog(
              library: _libraryModel.withKnownValues(const [
                KnownValue('Sample Artist', [KnownValue('Album 1')]),
              ]),
              titles: _viewTitles,
              title: _nominal,
              autofocus: false,
            ),
          ),
          _Specimen(
            'UnsortedList — files with their actions, then read only',
            width: 720,
            child: Column(
              children: [
                SizedBox(
                  height: 220,
                  child: UnsortedList(_unsortedFiles, editable: true),
                ),
                SizedBox(
                  height: 160,
                  child: UnsortedList(_unsortedFiles, editable: false),
                ),
              ],
            ),
          ),
          _Specimen(
            'KeepVersionsDialog — one checked, the others to the trash',
            width: 480,
            child: KeepVersionsDialog(
              _withFolders,
              _withFolders.versions.first,
            ),
          ),
        ],
      ),
      _Section('chrome', 'Chrome', 'StudioTitleBar at a bounded width.', [
        _Specimen(
          'StudioTitleBar — location, back, search, actions',
          width: 900,
          child: StudioTitleBar(
            location: 'To sort',
            onBack: () {},
            center: SizedBox(
              width: 360,
              child: LibrarySearchField(
                focusNode: _searchFocus,
                autofocus: false,
              ),
            ),
            trailing: IconButton(
              onPressed: () {},
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
        ),
        const _Specimen(
          'StudioTitleBar — brand only',
          width: 900,
          child: StudioTitleBar(),
        ),
        _Specimen(
          'Aurora palettes (seeded by title id)',
          width: 480,
          child: Wrap(
            spacing: Space.s,
            runSpacing: Space.s,
            children: [
              for (final seed in ['a', 'b', 'c', 'd', 'e', 'f'])
                SizedBox(
                  width: 140,
                  height: 80,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.xs),
                    child: CustomPaint(
                      painter: AuroraPainter(
                        AuroraPalette.of(seed, light: light),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ]),
      _Section(
        'brand',
        'Brand',
        'ReaHarvestLogo, the application icon shown in the interface.',
        [
          const _Specimen('Logo — default size', child: ReaHarvestLogo()),
          const _Specimen(
            'Logo — small',
            child: ReaHarvestLogo(size: IconSize.m),
          ),
        ],
      ),
    ];
  }
}

// --- Mock data -------------------------------------------------------------

const _library = LibraryId('showcase');

final _libraryModel = Library(
  id: _library,
  mode: LibraryMode.local,
  layout: Layout.classic(),
);

Title _title(
  String id, {
  required Map<String, String> levels,
  String? status,
  int versions = 0,
  double? tempo,
  int? sampleRate,
  List<String> tags = const [],
  Map<String, String> versionStatuses = const {},
}) => Title(
  id: NodeId(id),
  libraryId: _library,
  path: levels.values.join('/'),
  levels: levels,
  tags: tags,
  // The title status is derived: [status] goes to the first version.
  versionStatuses: {
    if (status != null && versions > 0) '$id-0': status,
    ...versionStatuses,
  },
  versions: [
    for (var v = 0; v < versions; v++)
      Version(
        fileName: '${levels.values.last} v${v + 1}.rpp',
        modified: DateTime(2026, 11, 12).subtract(Duration(days: v * 3)),
        size: 1,
        tempo: tempo,
        sampleRate: sampleRate,
        metadata: VersionMetadata(
          id: VersionId('$id-$v'),
          owner: const MemberId('me'),
          label: 'take ${v + 1}',
        ),
      ),
  ],
);

final _nominal = _title(
  'nominal',
  levels: {'artist': 'Sample Artist', 'album': 'Album 1', 'title': 'Slow Tide'},
  status: 'mixing',
  versions: 6,
  tempo: 92,
  sampleRate: 48000,
  tags: const ['live', 'standard tuning', 'rehearsal'],
  versionStatuses: const {
    'nominal-0': 'mixing',
    'nominal-1': 'recording',
    'nominal-3': 'writing',
  },
);

/// A title whose versions are folders, as in a layout library.
final _withFolders = Title(
  id: const NodeId('folders'),
  libraryId: _library,
  path: 'Sample Artist/Album 1/Slow Tide',
  levels: const {'title': 'Slow Tide'},
  versions: [
    for (var v = 3; v >= 1; v--)
      Version(
        fileName: 'Versions/Slow Tide v$v/Slow Tide v$v.rpp',
        folder: 'Slow Tide v$v',
        modified: DateTime(2026, 11, v),
        size: 1,
      ),
  ],
);

final _done = _title(
  'done',
  levels: {
    'artist': 'Other Artist',
    'album': 'Album 2',
    'title': 'First Light',
  },
  status: 'done',
  versions: 3,
  tempo: 120,
  sampleRate: 44100,
  tags: const ['acoustic'],
);

final _customStatus = _title(
  'custom',
  levels: {
    'artist': 'Sample Artist',
    'album': 'Album 1',
    'title': 'Glass Garden',
  },
  status: 'waiting for the strings',
  versions: 2,
  tempo: 76,
);

final _minimal = _title('minimal', levels: {'title': 'Untitled'});

final _bare = _title('bare', levels: {'title': 'Sketch'}, versions: 1);

final _overflow = _title(
  'overflow',
  levels: {
    'artist': 'The Extraordinarily Long Named Collective of Sound',
    'album': 'An Album Title That Keeps Going Far Beyond Reason',
    'disc': 'Disc 2 — Bonus Material',
    'title':
        'A Remarkably Long Song Title Meant To Break Every Layout Rule '
        'We Have Ever Written (Extended Midnight Remix)',
  },
  status: 'recording',
  versions: 999,
  tempo: 174.6,
  sampleRate: 96000,
  tags: const [
    'live',
    'standard tuning',
    'rehearsal',
    'a very long tag that cannot fit on the line',
    'demo',
    'bonus',
  ],
);

/// A title with every overview alert: a version using a plugin missing on
/// this machine, two versions sharing an id, one version not adopted.
final _alerts = Title(
  id: const NodeId('alerts'),
  libraryId: _library,
  path: 'Other Artist/Album 2/Copper Sky',
  levels: const {
    'artist': 'Other Artist',
    'album': 'Album 2',
    'title': 'Copper Sky',
  },
  // The title shows the most advanced status of its versions: recording.
  versionStatuses: const {
    'alerts-dup': 'recording',
    'Copper Sky rough.rpp': 'idea',
  },
  versions: [
    Version(
      fileName: 'Copper Sky drums.rpp',
      modified: DateTime(2026, 11, 14),
      size: 1,
      tempo: 104,
      metadata: const VersionMetadata(
        id: VersionId('alerts-dup'),
        owner: MemberId('me'),
        label: 'drums',
      ),
      plugins: const [
        PluginRef(
          kind: 'VST3',
          name: 'Fancy Reverb',
          identifier: 'FancyReverb.vst3',
        ),
      ],
    ),
    Version(
      fileName: 'Copper Sky drums copy.rpp',
      modified: DateTime(2026, 11, 13),
      size: 1,
      tempo: 104,
      metadata: const VersionMetadata(
        id: VersionId('alerts-dup'),
        owner: MemberId('alex'),
        label: 'drums (copy)',
      ),
    ),
    Version(
      fileName: 'Copper Sky rough.rpp',
      modified: DateTime(2026, 11, 2),
      size: 1,
    ),
  ],
);

final _titles = [_nominal, _alerts];

/// Titles of the list and tree specimens.
final _viewTitles = [_nominal, _done, _customStatus, _alerts, _minimal];

// --- Showcase layout -------------------------------------------------------

/// Rebuilds only [builder] when [notifier] changes.
class _Live<T> extends StatelessWidget {
  const _Live(this.notifier, this.builder);

  final ValueNotifier<T> notifier;
  final Widget Function(T value) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<T>(
    valueListenable: notifier,
    builder: (context, value, _) => builder(value),
  );
}

class _Section {
  const _Section(this.id, this.title, this.description, this.items);

  final String id;
  final String title;
  final String description;
  final List<Widget> items;
}

/// A section of the showcase.
class _SectionView extends StatelessWidget {
  const _SectionView(this.section);

  final _Section section;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xl + Space.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(section.title, style: Theme.of(context).textTheme.titleLarge),
          if (section.description.isNotEmpty) ...[
            const SizedBox(height: Space.xs),
            Text(
              section.description,
              style: TextStyle(color: context.colors.muted, fontSize: 13),
            ),
          ],
          const Divider(height: Space.l),
          Wrap(spacing: Space.l, runSpacing: Space.l, children: section.items),
        ],
      ),
    );
  }
}

final _unsortedFiles = [
  StorageEntry(
    path: 'Artist/Song/Unsorted/notes.txt',
    isDirectory: false,
    size: 2048,
    modified: DateTime(2026, 11, 20),
  ),
  StorageEntry(
    path: 'Artist/Song/Unsorted/lyrics.docx',
    isDirectory: false,
    size: 48000,
    modified: DateTime(2026, 11, 21),
  ),
];

/// One component under its label, at a bounded width (and height when
/// given, for widgets that fill their parent like the title card).
class _Specimen extends StatelessWidget {
  const _Specimen(
    this.label, {
    required this.child,
    this.width = 320,
    this.height,
  });

  final String label;
  final Widget child;
  final double width;
  final double? height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: context.legend.copyWith(color: context.colors.accent),
        ),
        const SizedBox(height: Space.s),
        if (height case final height?)
          SizedBox(height: height, child: child)
        else
          child,
      ],
    ),
  );
}

/// The overview of title [id] floating over a strip of cards, as in the
/// library.
class _OverviewStage extends StatelessWidget {
  const _OverviewStage(this.id);

  final NodeId id;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: overviewHeight + Space.xl,
    child: Stack(
      children: [
        Row(
          spacing: Space.m,
          children: [
            for (final t in [_nominal, _done, _customStatus, _overflow])
              SizedBox(
                width: _cardSize - 40,
                height: overviewHeight + Space.xl,
                child: TitleCard(t),
              ),
          ],
        ),
        Positioned(
          left: Space.m,
          right: Space.m,
          bottom: Space.s,
          height: overviewHeight,
          child: Overview(id),
        ),
      ],
    ),
  );
}

/// Placeholder for a state the component does not support yet.
class _Gap extends StatelessWidget {
  const _Gap(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.all(Space.m),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.s),
        border: Border.all(color: c.border, width: 1.5),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.design_services_outlined, color: c.muted, size: 28),
          const SizedBox(height: Space.s),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: c.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// The tasks zone under the glass pane of a running foreground task. The popup
/// comes first, as in the app (the navigator is painted before the lock), so
/// that the lock cannot blur it.
class _LockedZone extends StatelessWidget {
  const _LockedZone();

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      foregroundLockedProvider.overrideWithValue(true),
      foregroundPopupShownProvider.overrideWithBuild((ref, notifier) => true),
    ],
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ProgressPopup(
          BackgroundTask(
            id: 1,
            label: _lockedTaskLabel,
            progress: 0.5,
            step: _lockedTaskStep,
          ),
          onCancel: _ignore,
        ),
        ForegroundLock(child: TasksZone()),
      ],
    ),
  );
}

String _lockedTaskLabel(AppLocalizations l10n) => l10n.taskFix(2);

String _lockedTaskStep(AppLocalizations l10n) => l10n.taskStepCheck;

void _ignore() {}

/// The interactive card of the "To sort" section, with its own state: a
/// change rebuilds the card only, not the whole showcase.
class _CandidateCardSpecimen extends StatefulWidget {
  const _CandidateCardSpecimen();

  @override
  State<_CandidateCardSpecimen> createState() => _CandidateCardSpecimenState();
}

class _CandidateCardSpecimenState extends State<_CandidateCardSpecimen> {
  bool _cardSelected = true;
  bool _cardAncestors = true;
  bool _cardSameStatus = true;
  String? _cardStatus = 'mixing';
  bool _cardForce = false;
  final _cardVersions = [
    const FixVersion(
      'Jazz/Paper Boats/Alice/take 1.rpp',
      folder: 'take 1',
      label: 'take 1',
      owner: MemberId('alice'),
      ownerName: 'Alice',
    ),
    // A folder edited by hand: the switch is on.
    const FixVersion(
      'Jazz/Paper Boats/mix.rpp',
      folder: 'mix',
      label: 'Final mix',
    ),
  ];

  @override
  Widget build(BuildContext context) => CandidateCard(
    title: 'Paper Boats',
    subtitle: 'Jazz',
    issues: const [
      'Titles placed too high · 1',
      'Folders at the wrong level · 1',
      'Projects outside a version folder · 1',
    ],
    fix: 'Organize into version folders at Rock/_Unassigned/Paper Boats',
    moves: const ['Move Jazz/Paper Boats → Jazz/_Unassigned/Paper Boats'],
    ancestorMove: 'Move Jazz → Rock',
    moveAncestors: _cardAncestors,
    onMoveAncestors: (on) => setState(() => _cardAncestors = on),
    selected: _cardSelected,
    onSelected: (on) => setState(() => _cardSelected = on),
    statuses: _showcaseStatuses,
    sameStatus: _cardSameStatus,
    onSameStatus: (on) => setState(() => _cardSameStatus = on),
    status: _cardStatus,
    onStatus: (s) => setState(() => _cardStatus = s),
    force: _cardForce,
    onForce: (on) => setState(() => _cardForce = on),
    versions: [
      for (final (i, v) in _cardVersions.indexed)
        VersionFields(
          key: ValueKey(v.source),
          project: v.source.substring('Jazz/Paper Boats/'.length),
          version: v,
          members: _showcaseMembers,
          statuses: _cardSameStatus ? null : _showcaseStatuses,
          onChanged: (changed) => setState(() => _cardVersions[i] = changed),
          onMove: () {},
        ),
    ],
  );
}
