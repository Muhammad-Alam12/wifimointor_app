import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/models/models.dart';
import '../data/repositories/repositories.dart';
import '../services/native_bridge.dart';

enum UsageRange { today, yesterday, last7, last30, custom }

enum UsageSource { android, app }

class UsageMath {
  UsageMath._();

  static DateTime dayStart(DateTime t) => DateTime(t.year, t.month, t.day);

  static (DateTime, DateTime) rangeBounds(UsageRange r, {DateTime? now, DateTime? customStart, DateTime? customEnd}) {
    final n = now ?? DateTime.now();
    final today = dayStart(n);
    return switch (r) {
      UsageRange.today => (today, n),
      UsageRange.yesterday => (today.subtract(const Duration(days: 1)), today),
      UsageRange.last7 => (today.subtract(const Duration(days: 6)), n),
      UsageRange.last30 => (today.subtract(const Duration(days: 29)), n),
      UsageRange.custom => (
          dayStart(customStart ?? today),
          customEnd == null ? n : dayStart(customEnd).add(const Duration(days: 1)),
        ),
    };
  }

  /// Buckets of [size] covering [start, end), aligned to local midnight for days.
  static List<(DateTime, DateTime)> buckets(DateTime start, DateTime end, {required bool hourly}) {
    final out = <(DateTime, DateTime)>[];
    var s = start;
    while (s.isBefore(end)) {
      final next = hourly ? DateTime(s.year, s.month, s.day, s.hour + 1) : DateTime(s.year, s.month, s.day + 1);
      out.add((s, next.isAfter(end) ? end : next));
      s = next;
    }
    return out;
  }

  /// Aggregates app-recorded samples into buckets (by sample start time).
  static List<UsageBucket> fromSamples(List<UsageSample> samples, List<(DateTime, DateTime)> buckets) {
    return buckets.map((b) {
      var wr = 0, wt = 0, mr = 0, mt = 0;
      for (final s in samples) {
        if (s.start.isBefore(b.$1) || !s.start.isBefore(b.$2)) continue;
        if (s.networkType == 'Mobile data') {
          mr += s.rxBytes;
          mt += s.txBytes;
        } else {
          wr += s.rxBytes;
          wt += s.txBytes;
        }
      }
      return UsageBucket(start: b.$1, end: b.$2, wifiRx: wr, wifiTx: wt, mobileRx: mr, mobileTx: mt);
    }).toList();
  }

  /// Groups daily buckets into weeks starting on Monday.
  static List<UsageBucket> weekly(List<UsageBucket> daily) {
    final map = <DateTime, List<UsageBucket>>{};
    for (final d in daily) {
      final monday = dayStart(d.start).subtract(Duration(days: d.start.weekday - 1));
      map.putIfAbsent(monday, () => []).add(d);
    }
    final keys = map.keys.toList()..sort();
    return keys.map((k) {
      final l = map[k]!;
      final hasMobile = l.any((b) => b.mobileRx != null);
      return UsageBucket(
        start: k,
        end: k.add(const Duration(days: 7)),
        wifiRx: l.fold(0, (a, b) => a + b.wifiRx),
        wifiTx: l.fold(0, (a, b) => a + b.wifiTx),
        mobileRx: hasMobile ? l.fold<int>(0, (a, b) => a + (b.mobileRx ?? 0)) : null,
        mobileTx: hasMobile ? l.fold<int>(0, (a, b) => a + (b.mobileTx ?? 0)) : null,
      );
    }).toList();
  }
}

class UsageController extends ChangeNotifier {
  UsageController(this.platform, this.repo);

  final NetworkPlatform platform;
  final UsageRepository repo;

  UsageRange range = UsageRange.last7;
  DateTime? customStart;
  DateTime? customEnd;
  bool loading = false;
  String? error;
  bool hasUsageAccess = false;
  bool mobileSupported = true;
  UsageSource source = UsageSource.app;
  List<UsageBucket> buckets = [];
  List<UsageSample> samples = [];
  bool hourly = false;
  bool _disposed = false;

  int get totalRx => buckets.fold(0, (a, b) => a + b.rx);
  int get totalTx => buckets.fold(0, (a, b) => a + b.tx);
  int get wifiTotal => buckets.fold(0, (a, b) => a + b.wifiTotal);
  int get mobileTotal => buckets.fold(0, (a, b) => a + b.mobileTotal);
  List<UsageBucket> get weeklyBuckets => UsageMath.weekly(buckets);

  Future<void> setRange(UsageRange r, {DateTime? start, DateTime? end}) async {
    range = r;
    if (r == UsageRange.custom) {
      customStart = start;
      customEnd = end;
    }
    await load();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    _notify();
    try {
      hasUsageAccess = await platform.hasUsageAccess();
      final (start, end) = UsageMath.rangeBounds(range, customStart: customStart, customEnd: customEnd);
      hourly = end.difference(start) <= const Duration(days: 1, hours: 1);
      final slots = UsageMath.buckets(start, end, hourly: hourly);
      samples = await repo.samples(start, end);
      if (hasUsageAccess) {
        source = UsageSource.android;
        final res = await platform.queryUsage([...slots.map((e) => e.$1), slots.isEmpty ? end : slots.last.$2]);
        mobileSupported = res.mobileSupported;
        buckets = res.buckets;
      } else {
        source = UsageSource.app;
        buckets = UsageMath.fromSamples(samples, slots);
      }
    } on PlatformException catch (e) {
      error = e.message ?? 'Could not read usage history.';
    } catch (e) {
      error = 'Could not read usage history.';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> openUsageAccess() => platform.openUsageAccessSettings();

  Future<void> clearHistory() async {
    await repo.clear();
    await load();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
