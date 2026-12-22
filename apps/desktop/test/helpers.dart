import 'dart:io';

import 'package:reaharvest/state/providers.dart';
import 'package:reaharvest/state/reaper.dart';
import 'package:reaharvest/state/window_behavior.dart';
import 'package:reaharvest_library/reaharvest_library.dart';

/// The detection answer for a REAPER that is [running] or closed.
ReaperStatus reaperStatus(bool running) =>
    running ? ReaperStatus.running : ReaperStatus.notRunning;

/// Keeps settings in memory instead of writing a file.
class MemorySettings extends SettingsNotifier {
  final saved = <AppSettings>[];

  /// Whether saving fails.
  var failing = false;

  @override
  Future<void> persist(AppSettings settings) async {
    if (failing) throw const FileSystemException('disk full');
    saved.add(settings);
  }
}

class FakeShell implements WindowShell {
  final calls = <String>[];

  @override
  Future<void> minimize() async => calls.add('minimize');

  @override
  Future<void> hide() async => calls.add('hide');

  @override
  Future<void> show() async => calls.add('show');

  @override
  Future<void> destroy() async => calls.add('destroy');

  @override
  Future<void> setTray(TrayLabels? labels) async =>
      calls.add(labels == null ? 'tray off' : 'tray ${labels.open}');
}
