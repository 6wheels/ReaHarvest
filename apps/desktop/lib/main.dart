import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:reaharvest_index/reaharvest_index.dart';
import 'package:reaharvest_library/reaharvest_library.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'app_paths.dart';
import 'app_window.dart';
import 'demo_titles.dart';
import 'logs.dart';
import 'perf_marks.dart';
import 'single_instance.dart';
import 'state/migration_actions.dart';
import 'state/navigation.dart';
import 'state/desktop_window_shell.dart';
import 'state/providers.dart';
import 'state/window_behavior.dart';
import 'ui/dialogs/error_dialog.dart';
import 'ui/shell/quit_dialog.dart';
import 'ui/settings/settings_recovery.dart';
import 'window_shown.dart';

const _demo = bool.fromEnvironment('REAHARVEST_DEMO');

/// Data folder injected at build time (demo, tests); wins over portable mode.
const _dataDir = String.fromEnvironment('REAHARVEST_DATA_DIR');

/// The lock and the activation server, kept until the process ends: the
/// operating system frees the lock then.
final _held = <Object>[];

/// A second launch on a data folder in use: asks the running instance to show
/// its window. Nothing is started, only a log line is left.
Future<void> _showRunningInstance(String dataDir) async {
  final reached = await requestActivation(dataDir);
  // Best effort: the second launch quits whatever happens to its log.
  try {
    final logs = p.join(dataDir, 'logs');
    Directory(logs).createSync(recursive: true);
    LogFiles(logs).write(
      LogRecord(
        Level.INFO,
        reached
            ? 'Already running: the window was asked to show'
            : 'Already running, but it did not answer: quitting',
        'app',
      ),
    );
  } on Object {
    // Nothing to do: it quits all the same.
  }
}

/// Entry point: the only place where concrete adapters are created and
/// injected (SPEC §7.2).
Future<void> main() async {
  final mainTime = DateTime.now();
  // Each step of startup, timed from here, logged once the window is shown.
  final startup = StepTimes('Startup');
  WidgetsFlutterBinding.ensureInitialized();
  startup.mark('binding');

  final appData = _dataDir.isEmpty ? appDataDirectory() : _dataDir;
  String path(String name) =>
      dataFilePath(name, appData: appData, injected: _dataDir.isNotEmpty);
  final settingsPath = path('settings.json');
  final indexPath = path('index.sqlite');
  // One instance per data folder, the one of settings.json (SPEC §5.1):
  // checked before anything is read or written, and before the window
  // options (the runner shows the window with the first frame only).
  final dataDir = p.dirname(settingsPath);
  // A lock that cannot be taken for another reason than a conflict (volume
  // without locks, folder not writable) lets the application start without
  // it, with a warning in the log.
  String? lockWarning;
  try {
    final lock = InstanceLock.tryAcquire(dataDir);
    if (lock == null) {
      await _showRunningInstance(dataDir);
      exit(0); // coverage:ignore-line
    }
    _held.add(lock);
  } on FileSystemException catch (e) {
    lockWarning = 'The instance lock cannot be taken, starting without it: $e';
  }
  Directory(appData).createSync(recursive: true);

  final window = appWindow;
  startup.mark('window init');
  // Not shown here: the runner shows the window with its first frame.
  window
    ?..minimumSize = const Size(900, 600).toNative()
    ..titleBarStyle = TitleBarStyle.hidden
    ..isWindowControlButtonsVisible = true;
  startup.mark('window options');

  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Inter',
    ], await rootBundle.loadString('assets/fonts/Inter-OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'JetBrains Mono',
    ], await rootBundle.loadString('assets/fonts/JetBrainsMono-OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'REAPER logo',
    ], await rootBundle.loadString('assets/third_party/reaper/NOTICE'));
  });

  // Logs next to the settings (portable mode included, SPEC §8).
  final logFolder = p.join(dataDir, 'logs');
  startLogging(logFolder);
  startup.mark('logging');
  if (lockWarning != null) Logger('app').warning(lockWarning);
  Logger('app').info('Started; settings: $settingsPath, index: $indexPath');
  if (window == null) Logger('app').warning('The window was not found');
  // Unexpected errors are logged and shown in a popup (SPEC §5.2).
  var running = false;
  void unexpected(Object error, StackTrace? stack) {
    Logger('app').severe('Unexpected error', error, stack);
    // Before runApp, no first frame comes to show the window: shown here,
    // so that it can be closed.
    if (!running) window?.show();
    showErrorDialog(error, stack);
  }

  FlutterError.onError = (d) => unexpected(d.exception, d.stack);
  PlatformDispatcher.instance.onError = (error, stack) {
    unexpected(error, stack);
    return true;
  };
  final settingsFile = SettingsFile(settingsPath);
  final settings = await loadSettingsOrRecover(settingsFile, show: runApp);
  startup.mark('settings');
  // Written in background isolates only; read here, read-only (SPEC §7.1).
  await createIndex(indexPath);
  startup.mark('index');

  late final ProviderContainer container;
  final shell = DesktopWindowShell(
    window,
    () => container.read(windowBehaviorProvider),
    startup,
  );
  container = ProviderContainer(
    overrides: [
      windowShellProvider.overrideWithValue(shell),
      quitConfirmerProvider.overrideWithValue(confirmQuit),
      logFolderProvider.overrideWithValue(logFolder),
      settingsFileProvider.overrideWithValue(settingsFile),
      initialSettingsProvider.overrideWithValue(settings),
      indexPathProvider.overrideWithValue(indexPath),
      localIndexProvider.overrideWithValue(
        LocalIndex.open(indexPath, readOnly: true),
      ),
      if (_demo) ...[
        titlesProvider.overrideWithValue(demoTitles()),
        indexedLibrariesProvider.overrideWithValue({
          demoLibrary.id: demoLibrary,
        }),
        issuesProvider.overrideWithValue(const []),
        toSortProvider.overrideWithValue(const []),
      ],
    ],
  );
  await shell.start();
  // Without the lock, nobody is asked to show the window.
  if (_held.isNotEmpty) {
    _held.add(await ActivationServer.start(dataDir, shell.show));
  }
  container.read(windowBehaviorProvider).start();
  startup.mark('shell');
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const ReaHarvestApp(),
    ),
  );
  running = true;
  startup.mark('runApp');
  final firstFrame = Completer<void>();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    startup.mark('first frame');
    firstFrame.complete();
  });
  final shown = Future.wait([firstFrame.future, shell.shown]);
  unawaited(shown.then((_) => Logger('app').info(startup.line)));
  // Benchmark build only (`REAHARVEST_PERF`), run by tool/perf/bench.dart.
  // coverage:ignore-start
  if (perfMode) {
    startPerfMarks(
      container,
      appData,
      main: mainTime,
      window: window,
      shown: shell.shown,
    );
  }
  // coverage:ignore-end
  // Indexed titles are shown at once; once the window is shown, the scan
  // refreshes them, then the fixes left to undo are offered. The event of
  // the window shown may never come: the scan then starts a bit later.
  if (!_demo) {
    unawaited(
      startWhenShown(
        shown,
        () => container.read(migrationActionsProvider).startup(),
      ),
    );
  }
}
