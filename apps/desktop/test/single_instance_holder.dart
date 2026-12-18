import 'dart:io';

// Run by dart alone, without package resolution: a relative import.
// ignore: avoid_relative_lib_imports
import '../lib/single_instance.dart';

/// Child process of the lock tests: takes the lock of the folder given as
/// argument, tells whether it got it, and holds it until killed.
Future<void> main(List<String> args) async {
  final lock = InstanceLock.tryAcquire(args.single);
  stdout.writeln(lock == null ? 'refused' : 'locked');
  await stdout.flush();
  if (lock != null) await Future<void>.delayed(const Duration(minutes: 5));
}
