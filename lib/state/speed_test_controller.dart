import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/models/models.dart';
import '../data/repositories/repositories.dart';
import '../services/speed_test_service.dart';
import 'network_controller.dart';

class SpeedTestController extends ChangeNotifier {
  SpeedTestController(this.repo, this.network, {SpeedTestEngine Function()? engineFactory})
      : _engineFactory = engineFactory ?? (() => SpeedTestEngine());

  final SpeedTestRepository repo;
  final NetworkController network;
  final SpeedTestEngine Function() _engineFactory;

  SpeedTestProgress progress = SpeedTestProgress.idle;
  List<SpeedTestResult> history = [];
  SpeedTestResult? lastResult;
  SpeedTestEngine? _engine;
  StreamSubscription<SpeedTestProgress>? _sub;
  bool _disposed = false;

  bool get running => _engine != null;

  Future<void> loadHistory() async {
    history = await repo.history();
    _notify();
  }

  Future<void> start() async {
    if (running) return;
    await network.refresh();
    final net = network.snapshot;
    if (net == null || !net.connected) {
      progress = const SpeedTestProgress(
          phase: SpeedPhase.failed, error: 'You are offline. Connect to Wi-Fi or mobile data first.');
      _notify();
      return;
    }
    final engine = _engineFactory();
    _engine = engine;
    lastResult = null;
    progress = const SpeedTestProgress(phase: SpeedPhase.connecting);
    _notify();
    _sub = engine.progress.listen((p) {
      progress = p;
      _notify();
    });
    final started = DateTime.now();
    final end = await engine.run();
    await _sub?.cancel();
    _sub = null;
    await engine.dispose();
    _engine = null;
    progress = end;
    if (end.phase == SpeedPhase.done) {
      final r = SpeedTestResult(
        startedAt: started,
        downloadMbps: end.downloadMbps,
        uploadMbps: end.uploadMbps,
        pingMs: end.pingMs,
        jitterMs: end.jitterMs,
        duration: end.elapsed,
        serverName: engine.server.name,
        serverLocation: end.serverLocation,
        connectionType: net.connectionTypeLabel,
        ssid: net.onWifi ? net.ssid : null,
        downloadedBytes: end.downloadedBytes,
        uploadedBytes: end.uploadedBytes,
      );
      try {
        await repo.save(r);
      } catch (_) {}
      lastResult = r;
      await loadHistory();
    }
    _notify();
  }

  void stop() => _engine?.cancel();

  void reset() {
    if (running) return;
    progress = SpeedTestProgress.idle;
    _notify();
  }

  Future<void> deleteResult(SpeedTestResult r) async {
    if (r.id != null) await repo.delete(r.id!);
    await loadHistory();
  }

  Future<void> clearHistory() async {
    await repo.clear();
    await loadHistory();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _engine?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
