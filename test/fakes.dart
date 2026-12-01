import 'package:wifi_monitor/data/models/models.dart';
import 'package:wifi_monitor/services/native_bridge.dart';
import 'package:wifi_monitor/services/permission_service.dart';

/// Test double for the Android bridge with configurable responses.
class FakePlatform implements NetworkPlatform {
  Map<String, Object?> info;
  bool usageAccess;
  int rx = 1000000;
  int tx = 200000;
  int elapsed = 0;
  ArpResult arp = const ArpResult(false, []);
  List<UsageBucket> Function(List<DateTime>)? usage;

  FakePlatform({Map<String, Object?>? info, this.usageAccess = false}) : info = info ?? wifiInfo();

  static Map<String, Object?> wifiInfo({int rssi = -58, String? ssid = 'HomeNet'}) => {
        'connected': true,
        'transport': 'wifi',
        'onWifi': true,
        'wifiEnabled': true,
        'locationEnabled': true,
        'internetValidated': true,
        'internetCapable': true,
        'ssid': ssid,
        'bssid': 'aa:bb:cc:dd:ee:ff',
        'rssi': rssi,
        'frequency': 5180,
        'linkSpeedMbps': 866,
        'securityType': 'WPA3-Personal (SAE)',
        'ipv4': '192.168.1.23',
        'prefixLength': 24,
        'gateway': '192.168.1.1',
        'dnsServers': ['192.168.1.1'],
      };

  static Map<String, Object?> mobileInfo() => {
        'connected': true,
        'transport': 'cellular',
        'onWifi': false,
        'wifiEnabled': false,
        'locationEnabled': true,
        'internetValidated': true,
        'internetCapable': true,
        'ipv4': '10.45.2.9',
        'dnsServers': ['10.0.0.53'],
      };

  static Map<String, Object?> offlineInfo() => {
        'connected': false,
        'transport': 'none',
        'onWifi': false,
        'wifiEnabled': true,
        'locationEnabled': true,
        'internetValidated': false,
        'internetCapable': false,
      };

  @override
  Future<NetworkSnapshot> getNetworkInfo() async => NetworkSnapshot.fromMap(info);

  @override
  Future<TrafficTotals> getTrafficTotals() async {
    elapsed += 2000;
    rx += 500000;
    tx += 50000;
    return TrafficTotals(totalRx: rx, totalTx: tx, elapsedMs: elapsed, wall: DateTime.now());
  }

  @override
  Future<bool> hasUsageAccess() async => usageAccess;

  @override
  Future<DailyUsageResult> queryUsage(List<DateTime> boundaries) async =>
      DailyUsageResult(usage?.call(boundaries) ?? [], true);

  @override
  Future<ArpResult> readArpTable() async => arp;

  @override
  Future<bool> acquireMulticastLock() async => false;

  @override
  Future<void> releaseMulticastLock() async {}

  @override
  Future<bool> openAppSettings() async => true;

  @override
  Future<bool> openLocationSettings() async => true;

  @override
  Future<bool> openUsageAccessSettings() async => true;

  @override
  Future<bool> openWifiSettings() async => true;
}

class FakePermissions extends PermissionService {
  LocationAccess access;
  FakePermissions([this.access = LocationAccess.granted]);

  @override
  Future<LocationAccess> locationStatus() async => access;

  @override
  Future<LocationAccess> requestLocation() async => access;
}
