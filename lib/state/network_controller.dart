import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/models/models.dart';
import '../data/repositories/repositories.dart';
import '../services/native_bridge.dart';
import '../services/permission_service.dart';
import 'settings_controller.dart';

/// Throughput of this phone (all apps), from consecutive TrafficStats readings.
class Throughput {
  final double downBps;
  final double upBps;
  final DateTime at;
  const Throughput(this.downBps, this.upBps, this.at);
}

/// Owns the current network snapshot and light-weight live polling.
/// Polling only runs while a screen that needs it is visible and the app is
/// in the foreground, to keep battery use low.
class NetworkController extends ChangeNotifier with WidgetsBindingObserver {
  NetworkController(this.platform, this.permissions, this.usageRepo, this.settings) {
    WidgetsBinding.instance.addObserver(this);
  }

  final NetworkPlatform platform;
  final PermissionService permissions;
  final UsageRepository usageRepo;
  final SettingsController settings;

  NetworkSnapshot? snapshot;
  bool loading = false;
  String? error;
  LocationAccess? locationAccess;
  Throughput? throughput;
  bool trafficSupported = true;

  bool _resumed = true;
  int _liveClients = 0;
  Timer? _liveTimer;
  Timer? _infoTimer;
  Timer? _sampleTimer;
  TrafficTotals? _lastTotals;
  TrafficTotals? _sampleBase;
  bool _disposed = false;

  Future<void> init() async {
    locationAccess = await permissions.locationStatus();
    await refresh();
    _startSampler();
  }

  Future<void> refresh() async {
    if (loading) return;
    loading = true;
    error = null;
    _notify();
    try {
      snapshot = await platform.getNetworkInfo();
      locationAccess = await permissions.locationStatus();
    } on PlatformException catch (e) {
      error = e.message ?? 'Could not read network information.';
    } catch (e) {
      error = 'Could not read network information.';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<LocationAccess> requestLocation() async {
    final r = await permissions.requestLocation();
    locationAccess = r;
    await refresh();
    return r;
  }

  // ------------------------------------------------------------ live polling

  /// Called by screens that show live values (dashboard). Ref-counted.
  void attachLive() {
    _liveClients++;
    _updateTimers();
  }

  void detachLive() {
    _liveClients = (_liveClients - 1).clamp(0, 1 << 20);
    _updateTimers();
  }

  void _updateTimers() {
    final want = _liveClients > 0 && _resumed;
    if (want && _liveTimer == null) {
      _lastTotals = null;
      _pollThroughput();
      _liveTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pollThroughput());
      _infoTimer = Timer.periodic(const Duration(seconds: 10), (_) => refresh());
    } else if (!want && _liveTimer != null) {
      _liveTimer?.cancel();
      _infoTimer?.cancel();
      _liveTimer = null;
      _infoTimer = null;
      throughput = null;
    }
  }

  Future<void> _pollThroughput() async {
    try {
      final t = await platform.getTrafficTotals();
      if (!t.supported) {
        trafficSupported = false;
        _notify();
        return;
      }
      final prev = _lastTotals;
      _lastTotals = t;
      if (prev == null || !prev.supported) return;
      final dtMs = t.elapsedMs - prev.elapsedMs;
      if (dtMs <= 0) return;
      final drx = t.totalRx! - prev.totalRx!;
      final dtx = t.totalTx! - prev.totalTx!;
      if (drx < 0 || dtx < 0) return; // counters reset
      throughput = Throughput(drx * 8000 / dtMs, dtx * 8000 / dtMs, DateTime.now());
      _notify();
    } catch (_) {
      // Transient failure; keep last value.
    }
  }

  // ------------------------------------------------------------ usage sampler

  void _startSampler() {
    _sampleTimer?.cancel();
    if (!_resumed) return;
    _sampleTimer = Timer.periodic(const Duration(minutes: 1), (_) => recordSample());
    recordSample();
  }

  /// Stores this phone's traffic since the last sample, tagged with the network
  /// that was active. Only records while the app is open.
  Future<void> recordSample() async {
    if (!settings.recordUsage) {
      _sampleBase = null;
      return;
    }
    try {
      final t = await platform.getTrafficTotals();
      if (!t.supported) return;
      final base = _sampleBase;
      _sampleBase = t;
      if (base == null) return;
      final dt = t.elapsedMs - base.elapsedMs;
      if (dt <= 0 || dt > const Duration(minutes: 30).inMilliseconds) return;
      final rx = t.totalRx! - base.totalRx!;
      final tx = t.totalTx! - base.totalTx!;
      if (rx < 0 || tx < 0 || rx + tx == 0) return;
      final s = snapshot;
      await usageRepo.add(UsageSample(
        start: base.wall,
        end: t.wall,
        rxBytes: rx,
        txBytes: tx,
        networkType: s?.connectionTypeLabel ?? 'Unknown',
        ssid: s?.onWifi == true ? s?.ssid : null,
      ));
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _resumed) return;
    _resumed = resumed;
    if (resumed) {
      _sampleBase = null;
      refresh();
      _startSampler();
    } else {
      recordSample();
      _sampleTimer?.cancel();
      _sampleTimer = null;
    }
    _updateTimers();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _liveTimer?.cancel();
    _infoTimer?.cancel();
    _sampleTimer?.cancel();
    super.dispose();
  }
}
