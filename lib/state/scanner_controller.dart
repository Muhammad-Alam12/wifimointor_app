import 'package:flutter/foundation.dart';

import '../data/models/models.dart';
import '../data/repositories/repositories.dart';
import '../services/network_scanner.dart';
import 'network_controller.dart';

class ScannerController extends ChangeNotifier {
  ScannerController(this.scanner, this.repo, this.network);

  final NetworkScanner scanner;
  final DeviceRepository repo;
  final NetworkController network;

  bool scanning = false;
  ScanProgress? progress;
  ScanResult? lastScan;
  DateTime? lastScanAt;
  String? error;
  List<NetworkDevice> devices = [];
  String? networkKey;
  bool _disposed = false;

  int get onlineCount => devices.where((d) => d.online).length;
  int get newCount => devices.where((d) => d.isNew).length;

  /// Loads stored devices for the currently connected network.
  Future<void> loadForCurrentNetwork() async {
    final net = network.snapshot;
    if (net == null) return;
    final key = net.networkKey;
    if (key == networkKey && devices.isNotEmpty) return;
    networkKey = key;
    final stored = await repo.devicesFor(key);
    // Without a fresh scan we cannot claim anything is online.
    devices = stored.map((d) => d.copyWith(online: false)).toList();
    _notify();
  }

  Future<void> scan() async {
    if (scanning) return;
    await network.refresh();
    final net = network.snapshot;
    error = null;
    if (net == null || !net.connected) {
      error = 'You are offline. Connect to your Wi-Fi network to scan it.';
      _notify();
      return;
    }
    scanning = true;
    progress = const ScanProgress(0, 1, 0, 'Starting');
    _notify();
    try {
      final result = await scanner.scan(
        net: net,
        onProgress: (p) {
          progress = p;
          _notify();
        },
      );
      networkKey = net.networkKey;
      devices = await repo.mergeScan(net.networkKey, result.devices, source: 'scan');
      lastScan = result;
      lastScanAt = DateTime.now();
    } on StateError catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Scan failed: $e';
    } finally {
      scanning = false;
      progress = null;
      _notify();
    }
  }

  void cancel() => scanner.cancel();

  Future<void> rename(NetworkDevice d, String? name) async {
    await repo.rename(d, name);
    devices = [
      for (final x in devices)
        if (x.identity == d.identity) x.copyWith(customName: name ?? '') else x
    ];
    _notify();
  }

  Future<List<DeviceEvent>> eventsFor(NetworkDevice d) => repo.events(networkKey: d.networkKey, identity: d.identity);

  Future<List<DeviceEvent>> networkEvents() async =>
      networkKey == null ? [] : repo.events(networkKey: networkKey);

  Future<void> clearHistory() async {
    await repo.clear();
    devices = [];
    lastScan = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    scanner.cancel();
    super.dispose();
  }
}
