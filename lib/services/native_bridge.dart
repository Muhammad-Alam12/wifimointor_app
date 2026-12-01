import 'package:flutter/services.dart';

import '../data/models/models.dart';

/// Raw cumulative traffic counters for this phone since boot (TrafficStats).
class TrafficTotals {
  final int? totalRx;
  final int? totalTx;
  final int? mobileRx;
  final int? mobileTx;
  final int elapsedMs;
  final DateTime wall;

  const TrafficTotals({
    this.totalRx,
    this.totalTx,
    this.mobileRx,
    this.mobileTx,
    required this.elapsedMs,
    required this.wall,
  });

  bool get supported => totalRx != null && totalTx != null;
}

class ArpEntry {
  final String ip;
  final String mac;
  const ArpEntry(this.ip, this.mac);
}

class ArpResult {
  final bool available;
  final List<ArpEntry> entries;
  const ArpResult(this.available, this.entries);
}

class DailyUsageResult {
  final List<UsageBucket> buckets;
  final bool mobileSupported;
  const DailyUsageResult(this.buckets, this.mobileSupported);
}

/// Abstraction so controllers can be unit-tested with a fake.
abstract class NetworkPlatform {
  Future<NetworkSnapshot> getNetworkInfo();
  Future<TrafficTotals> getTrafficTotals();
  Future<bool> hasUsageAccess();
  Future<DailyUsageResult> queryUsage(List<DateTime> boundaries);
  Future<ArpResult> readArpTable();
  Future<bool> acquireMulticastLock();
  Future<void> releaseMulticastLock();
  Future<bool> openUsageAccessSettings();
  Future<bool> openLocationSettings();
  Future<bool> openWifiSettings();
  Future<bool> openAppSettings();
}

/// MethodChannel implementation talking to NativeNetworkBridge.kt.
class NativeBridge implements NetworkPlatform {
  static const _ch = MethodChannel('wifi_monitor/native');

  @override
  Future<NetworkSnapshot> getNetworkInfo() async {
    final m = await _ch.invokeMapMethod<dynamic, dynamic>('getNetworkInfo');
    if (m == null) return NetworkSnapshot.disconnected();
    return NetworkSnapshot.fromMap(m);
  }

  @override
  Future<TrafficTotals> getTrafficTotals() async {
    final m = await _ch.invokeMapMethod<dynamic, dynamic>('getTrafficTotals') ?? {};
    int? i(String k) => (m[k] as num?)?.toInt();
    return TrafficTotals(
      totalRx: i('totalRx'),
      totalTx: i('totalTx'),
      mobileRx: i('mobileRx'),
      mobileTx: i('mobileTx'),
      elapsedMs: i('elapsedMs') ?? 0,
      wall: DateTime.fromMillisecondsSinceEpoch(i('wallMs') ?? DateTime.now().millisecondsSinceEpoch),
    );
  }

  @override
  Future<bool> hasUsageAccess() async => (await _ch.invokeMethod<bool>('hasUsageAccess')) ?? false;

  @override
  Future<DailyUsageResult> queryUsage(List<DateTime> boundaries) async {
    final m = await _ch.invokeMapMethod<dynamic, dynamic>('queryUsage', {
      'boundaries': boundaries.map((d) => d.millisecondsSinceEpoch).toList(),
    });
    final list = (m?['buckets'] as List?) ?? const [];
    final buckets = list.map((e) {
      final b = e as Map;
      int? i(String k) => (b[k] as num?)?.toInt();
      return UsageBucket(
        start: DateTime.fromMillisecondsSinceEpoch(i('start')!),
        end: DateTime.fromMillisecondsSinceEpoch(i('end')!),
        wifiRx: i('wifiRx') ?? 0,
        wifiTx: i('wifiTx') ?? 0,
        mobileRx: i('mobileRx'),
        mobileTx: i('mobileTx'),
      );
    }).toList();
    return DailyUsageResult(buckets, m?['mobileSupported'] == true);
  }

  @override
  Future<ArpResult> readArpTable() async {
    try {
      final m = await _ch.invokeMapMethod<dynamic, dynamic>('readArpTable');
      final entries = ((m?['entries'] as List?) ?? const [])
          .map((e) => ArpEntry((e as Map)['ip'] as String, e['mac'] as String))
          .toList();
      return ArpResult(m?['available'] == true, entries);
    } on PlatformException {
      return const ArpResult(false, []);
    }
  }

  @override
  Future<bool> acquireMulticastLock() async => (await _ch.invokeMethod<bool>('acquireMulticastLock')) ?? false;

  @override
  Future<void> releaseMulticastLock() => _ch.invokeMethod('releaseMulticastLock');

  @override
  Future<bool> openUsageAccessSettings() async => (await _ch.invokeMethod<bool>('openUsageAccessSettings')) ?? false;

  @override
  Future<bool> openLocationSettings() async => (await _ch.invokeMethod<bool>('openLocationSettings')) ?? false;

  @override
  Future<bool> openWifiSettings() async => (await _ch.invokeMethod<bool>('openWifiSettings')) ?? false;

  @override
  Future<bool> openAppSettings() async => (await _ch.invokeMethod<bool>('openAppSettings')) ?? false;
}
