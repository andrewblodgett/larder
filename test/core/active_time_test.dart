import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/active_time.dart';

void main() {
  final start = DateTime.utc(2026, 12, 16, 9);
  DateTime at(int seconds) => start.add(Duration(seconds: seconds));

  test('time counts while you keep doing something', () {
    final clock = ActiveClock(now: at(0));
    for (var s = 10; s <= 100; s += 10) {
      clock.touch(at(s));
    }
    expect(clock.total(at(100)), const Duration(seconds: 100));
  });

  test('it stops half a minute after your last input', () {
    final clock = ActiveClock(now: at(0))..touch(at(10));
    expect(clock.total(at(600)), const Duration(seconds: 40));
  });

  test('coming back starts it again, without counting the time away', () {
    final clock = ActiveClock(now: at(0))..touch(at(10)); // counts to 40
    clock.touch(at(500)); // back
    expect(clock.total(at(510)), const Duration(seconds: 50));
  });

  test('a post put back as Larder starts counts from your first input', () {
    final clock = ActiveClock(now: at(0), attended: false);
    expect(clock.total(at(600)), Duration.zero);
    clock.touch(at(600));
    expect(clock.total(at(610)), const Duration(seconds: 10));
  });

  test('nothing counts while the window is not focused', () {
    final clock = ActiveClock(now: at(0))
      ..touch(at(10))
      ..setFocused(false, at(20));
    clock.touch(at(25)); // the pointer crossing a window behind another
    expect(clock.total(at(60)), const Duration(seconds: 20));
    // Back at 60, but the last input was over half a minute before: only
    // the time after the next input counts.
    clock.setFocused(true, at(60));
    clock.touch(at(70));
    expect(clock.total(at(80)), const Duration(seconds: 30));
  });

  test('pieces taken add up to the total', () {
    final clock = ActiveClock(now: at(0));
    clock.touch(at(20));
    final first = clock.take(at(20));
    clock.touch(at(45));
    final second = clock.take(at(50));
    expect(first, const Duration(seconds: 20));
    expect(second, const Duration(seconds: 30));
    expect(clock.take(at(50)), Duration.zero);
    expect(clock.total(at(50)), first + second);
  });

  test('a clock read out of order does not count backwards', () {
    final clock = ActiveClock(now: at(10));
    clock.touch(at(5));
    expect(clock.total(at(20)), const Duration(seconds: 10));
  });
}
