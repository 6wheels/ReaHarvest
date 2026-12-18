/// Time between two progress events sent to the interface: often enough
/// for the meter to move smoothly, rarely enough for a long operation not
/// to be slowed by its messages.
const progressInterval = Duration(milliseconds: 100);

/// Lets through at most one progress event per [interval], measured by
/// [now]: the first one after a [reset] (a new step) and the last one of a
/// step (its count complete) always pass.
final class ProgressThrottle {
  ProgressThrottle({this.interval = progressInterval, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Duration interval;
  final DateTime Function() _now;

  /// When the last event passed; null after a [reset].
  DateTime? _last;

  /// Whether the event [done] of [total] passes; it then starts a new
  /// interval.
  bool pass(int done, int total) {
    final now = _now();
    if (done < total && _last != null && now.difference(_last!) < interval) {
      return false;
    }
    _last = now;
    return true;
  }

  /// A new step starts: its first event passes.
  void reset() => _last = null;
}
