import 'package:logging/logging.dart';

/// Completes once [shown] does, or after [delay] with a warning when the
/// window shown is not seen: what waits for it (the startup scan) then goes
/// on anyway, once.
Future<void> shownOrLate(
  Future<void> shown, {
  Duration delay = const Duration(seconds: 2),
}) => shown.timeout(
  delay,
  onTimeout: () => Logger('app').warning(
    'Window shown not seen after ${delay.inMilliseconds} ms: startup goes on',
  ),
);
