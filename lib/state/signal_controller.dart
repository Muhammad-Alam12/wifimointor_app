import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/models/models.dart';
import '../services/native_bridge.dart';

class SignalPoint {
  final DateTime at;
  final int rssi;
  final int? linkSpeed;
  const SignalPoint(this.at, this.rssi, this.linkSpeed);
}

/// Polls the Wi-Fi link every 2 seconds, only while the signal screen is open
/// and the app is in the foreground. Reading WifiInfo is cheap (no scan).
class SignalController extends ChangeNotifier with WidgetsBindingObserver {
  SignalController(this.platform, {this.interval = const Duration(seconds: 2), this.maxPoints = 90});

  final NetworkPlatform platform;
  final Duration interval;
  final int maxPoints;

  final List<SignalPoint> points = [];
  NetworkSnapshot? latest;
  String? error;
  Timer? _timer;
  bool _active = false;
  bool _disposed = false;

  int? get minRssi => points.isEmpty ? null : points.map((p) => p.rssi).reduce((a, b) => a < b ? a : b);
  int? get maxRssi => points.isEmpty ? null : points.map((p) => p.rssi).reduce((a, b) => a > b ? a : b);
  double? get avgRssi =>
      points.isEmpty ? null : points.map((p) => p.rssi).reduce((a, b) => a + b) / points.length;

  void start() {
    if (_active) return;
    _active = true;
    WidgetsBinding.instance.addObserver(this);
    _tick();
    _timer = Timer.periodic(interval, (_) => _tick());
  }

  void stop() {
    _active = false;
    _timer?.cancel();
    _timer = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  Future<void> _tick() async {
    try {
      final s = await platform.getNetworkInfo();
      latest = s;
      error = null;
      if (s.onWifi && s.rssi != null) {
        points.add(SignalPoint(DateTime.now(), s.rssi!, s.linkSpeedMbps));
        if (points.length > maxPoints) points.removeAt(0);
      }
    } catch (e) {
      error = 'Could not read Wi-Fi signal.';
    }
    if (!_disposed) notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_active) return;
    if (state == AppLifecycleState.resumed) {
      _timer ??= Timer.periodic(interval, (_) => _tick());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
