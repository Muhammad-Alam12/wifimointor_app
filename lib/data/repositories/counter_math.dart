/// Turns cumulative byte counters, read at irregular times, into usage per period.
class CounterReading {
  final DateTime at;
  final int rx;
  final int tx;
  const CounterReading(this.at, this.rx, this.tx);
}

class PeriodUsage {
  final int rx;
  final int tx;

  /// False when there was no reading before the period started, so usage at
  /// the start of the period could not be counted.
  final bool complete;
  final DateTime? firstReading;
  const PeriodUsage(this.rx, this.tx, {required this.complete, this.firstReading});
  int get total => rx + tx;
}

class CounterMath {
  CounterMath._();

  static const _wrap32 = 4294967296;

  /// Difference between two cumulative readings. A decrease means the
  /// counter restarted (router reboot, accounting period reset) unless it is
  /// a 32-bit counter that wrapped.
  static int delta(int prev, int cur, {bool wraps32 = false}) {
    if (cur >= prev) return cur - prev;
    if (wraps32 && prev > 3 * 1024 * 1024 * 1024) return cur + _wrap32 - prev;
    return cur;
  }

  /// Usage between [start] and [end] from [readings] (any order).
  /// Each interval between consecutive readings is attributed to the period
  /// containing the later reading; intervals that straddle the start are
  /// split proportionally by time.
  static PeriodUsage usage(List<CounterReading> readings, DateTime start, DateTime end, {bool wraps32 = false}) {
    final r = [...readings]..sort((a, b) => a.at.compareTo(b.at));
    var rx = 0.0, tx = 0.0;
    var hasBaseline = false;
    DateTime? first;
    for (var i = 1; i < r.length; i++) {
      final a = r[i - 1], b = r[i];
      if (!b.at.isAfter(start) || b.at.isAfter(end)) continue;
      final drx = delta(a.rx, b.rx, wraps32: wraps32);
      final dtx = delta(a.tx, b.tx, wraps32: wraps32);
      var frac = 1.0;
      if (a.at.isBefore(start)) {
        hasBaseline = true;
        final span = b.at.difference(a.at).inMilliseconds;
        frac = span <= 0 ? 1 : b.at.difference(start).inMilliseconds / span;
      } else if (a.at.isAtSameMomentAs(start)) {
        hasBaseline = true;
      }
      first ??= a.at;
      rx += drx * frac;
      tx += dtx * frac;
    }
    if (!hasBaseline) {
      // First reading inside the period: counted from that moment on.
      final inside = r.where((x) => !x.at.isBefore(start) && !x.at.isAfter(end));
      first = inside.isEmpty ? null : inside.first.at;
    }
    return PeriodUsage(rx.round(), tx.round(), complete: hasBaseline, firstReading: first);
  }
}
