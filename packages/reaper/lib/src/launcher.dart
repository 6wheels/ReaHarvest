import 'dart:io';

/// Command line opening [projectFile] in the running REAPER instance (or
/// starting REAPER when closed). [executable] is the `.app` bundle on macOS.
(String, List<String>) openProjectCommand(
  String executable,
  String projectFile, {
  String? os,
}) {
  os ??= Platform.operatingSystem;
  if (os == 'macos') return ('open', ['-a', executable, projectFile]);
  return (executable, ['-nonewinst', projectFile]);
}

// coverage:ignore-start
// Starts REAPER for real; the command line is tested via openProjectCommand.
/// Opens [projectFile] in REAPER, without waiting for it.
Future<void> openInReaper(String executable, String projectFile) async {
  final (exe, args) = openProjectCommand(executable, projectFile);
  await Process.start(exe, args, mode: ProcessStartMode.detached);
}
// coverage:ignore-end
