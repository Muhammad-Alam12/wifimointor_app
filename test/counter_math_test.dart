import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_monitor/data/repositories/counter_math.dart';

void main() {
  DateTime t(int day, int h, [int m = 0]) => DateTime(2026, 11, day, h, m);

  test('delta handles growth, reset and 32-bit wrap', () {
    expect(CounterMath.delta(100, 250), 150);
    expect(CounterMath.delta(5000, 200), 200); // reset: count since restart
    expect(CounterMath.delta(4294967000, 500, wraps32: true), 796);
    expect(CounterMath.delta(4294967000, 500), 500); // not a wrapping counter
  });

  test('usage within a day with a baseline before midnight is complete', () {
    final readings = [
      CounterReading(t(29, 23), 1000, 100),
      CounterReading(t(30, 1), 3000, 300), // 2h interval, 1h of it inside the day
      CounterReading(t(30, 12), 8000, 800),
      CounterReading(t(30, 20), 9000, 900),
    ];
    final u = CounterMath.usage(readings, t(30, 0), t(31, 0));
    expect(u.complete, isTrue);
    // half of first interval (1000) + 5000 + 1000
    expect(u.rx, 7000);
    expect(u.tx, 700);
  });

  test('first reading inside the period marks it incomplete', () {
    final readings = [
      CounterReading(t(30, 9), 1000, 10),
      CounterReading(t(30, 10), 1600, 70),
    ];
    final u = CounterMath.usage(readings, t(30, 0), t(31, 0));
    expect(u.complete, isFalse);
    expect(u.firstReading, t(30, 9));
    expect(u.rx, 600);
    expect(u.tx, 60);
  });

  test('counter reset (router reboot) mid-day counts bytes since reset', () {
    final readings = [
      CounterReading(t(29, 23, 59), 0, 0),
      CounterReading(t(30, 8), 5000, 500),
      CounterReading(t(30, 9), 300, 30), // rebooted
      CounterReading(t(30, 10), 1300, 130),
    ];
    final u = CounterMath.usage(readings, t(30, 0), t(31, 0));
    expect(u.rx, closeTo(5000 * (8 * 60) / (8 * 60 + 1) + 300 + 1000, 1));
  });

  test('readings outside the period are ignored and empty period is zero', () {
    final readings = [CounterReading(t(28, 10), 1, 1), CounterReading(t(28, 11), 9, 9)];
    final u = CounterMath.usage(readings, t(30, 0), t(31, 0));
    expect(u.total, 0);
    expect(u.complete, isFalse);
    expect(u.firstReading, isNull);
  });
}
