import 'package:reaharvest_repository/reaharvest_repository.dart';
import 'package:test/test.dart';

void main() {
  late DateTime now;
  late ProgressThrottle throttle;

  setUp(() {
    now = DateTime(2026, 12, 18);
    throttle = ProgressThrottle(now: () => now);
  });

  test('lets one event through per interval', () {
    expect(throttle.pass(1, 10), isTrue);
    now = now.add(progressInterval ~/ 2);
    expect(throttle.pass(2, 10), isFalse);
    now = now.add(progressInterval ~/ 2);
    expect(throttle.pass(3, 10), isTrue);
    expect(throttle.pass(4, 10), isFalse);
  });

  test('the last count of a step always passes', () {
    expect(throttle.pass(1, 2), isTrue);
    expect(throttle.pass(2, 2), isTrue);
  });

  test('the first event of a new step passes', () {
    expect(throttle.pass(1, 10), isTrue);
    throttle.reset();
    expect(throttle.pass(1, 5), isTrue);
    expect(throttle.pass(2, 5), isFalse);
  });
}
