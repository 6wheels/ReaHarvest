import 'package:logging/logging.dart';

/// Completes once [shown] does, or after [delay] with a warning when the
/// window shown is not seen: what waits for it (the startup scan) then goes
/// on anyway, once.
Future<void> shownOrLate(
  Future<Object?> shown, {
  Duration delay = const Duration(seconds: 2),
}) => shown
    .then<void>((_) {})
    .timeout(
      delay,
      onTimeout: () => Logger('app').warning(
        'Window shown not seen after ${delay.inMilliseconds} ms: '
        'startup goes on',
      ),
    );

/// Runs [startup] once the window is shown, or a bit later when its event
/// never comes ([shownOrLate]).
Future<void> startWhenShown(
  Future<Object?> shown,
  Future<void> Function() startup, {
  Duration delay = const Duration(seconds: 2),
}) => shownOrLate(shown, delay: delay).then((_) => startup());
