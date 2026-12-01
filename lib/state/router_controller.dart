import 'dart:async';

import 'package:flutter/widgets.dart';

import '../data/models/models.dart';
import '../data/repositories/repositories.dart';
import '../services/oui_lookup.dart';
import '../services/router_clients.dart';
import 'network_controller.dart';
import 'settings_controller.dart';
import 'usage_controller.dart';

enum RouterStatus { notConfigured, needsPassword, connecting, connected, error }

class RouterDeviceView {
  final NetworkDevice device;
  final PeriodUsage? today;
  final PeriodUsage? yesterday;
  const RouterDeviceView(this.device, this.today, this.yesterday);
}

/// Router monitoring through an authorised integration only (the router's own
/// admin API, signed in with the owner's credentials, or standard UPnP IGD).
class RouterController extends ChangeNotifier with WidgetsBindingObserver {
  RouterController(this.settings, this.network, this.devicesRepo, this.usageRepo, this.oui);

  final SettingsController settings;
  final NetworkController network;
  final DeviceRepository devicesRepo;
  final RouterUsageRepository usageRepo;
  final OuiLookup? oui;

  static const _kType = 'router_type';
  static const _kUrl = 'router_url';
  static const _kUser = 'router_user';

  RouterStatus status = RouterStatus.notConfigured;
  RouterIntegration? _client;
  RouterReading? reading;
  String? error;
  List<RouterDeviceView> devices = [];
  PeriodUsage? totalToday;
  PeriodUsage? totalYesterday;
  DateTime? lastRefresh;
  bool refreshing = false;
  Timer? _timer;
  bool _visible = false;
  bool _resumed = true;
  bool _disposed = false;

  String? get savedType => settings.getString(_kType);
  String? get savedUrl => settings.getString(_kUrl);
  String? get savedUser => settings.getString(_kUser);
  String? get routerId => _client?.id;
  String? get kind => _client?.kind;
  String get networkKey => 'router:${_client?.id ?? ''}';

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    final t = savedType;
    if (t == 'upnp') {
      unawaited(connectUpnp());
    } else if (t == 'openwrt') {
      status = RouterStatus.needsPassword;
      _notify();
    }
  }

  Future<void> connectOpenWrt({required String url, required String username, required String password}) async {
    var u = url.trim();
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'http://$u';
    final uri = Uri.tryParse(u);
    if (uri == null || uri.host.isEmpty) {
      error = 'Enter the router address, for example 192.168.1.1';
      status = RouterStatus.error;
      _notify();
      return;
    }
    status = RouterStatus.connecting;
    error = null;
    _notify();
    final client = OpenWrtClient(baseUrl: uri, username: username.trim(), password: password);
    try {
      await client.login();
      _replaceClient(client);
      await settings.setString(_kType, 'openwrt');
      await settings.setString(_kUrl, '${uri.scheme}://${uri.authority}');
      await settings.setString(_kUser, username.trim());
      status = RouterStatus.connected;
      await refresh();
    } on RouterException catch (e) {
      client.close();
      status = RouterStatus.error;
      error = e.message;
      _notify();
    }
  }

  Future<void> connectUpnp() async {
    status = RouterStatus.connecting;
    error = null;
    _notify();
    await network.refresh();
    final gw = network.snapshot?.gateway;
    if (gw == null || network.snapshot?.onWifi != true) {
      status = RouterStatus.error;
      error = 'Connect to your home Wi-Fi first.';
      _notify();
      return;
    }
    final c = await UpnpIgdClient.discover(gw);
    if (c == null) {
      status = RouterStatus.error;
      error = 'No UPnP router answered at $gw. UPnP may be disabled in your router settings, '
          'or the router does not support UPnP traffic counters.';
      _notify();
      return;
    }
    _replaceClient(c);
    await settings.setString(_kType, 'upnp');
    status = RouterStatus.connected;
    await refresh();
  }

  Future<void> disconnect({bool forget = true}) async {
    _client?.close();
    _client = null;
    reading = null;
    devices = [];
    totalToday = totalYesterday = null;
    status = RouterStatus.notConfigured;
    if (forget) {
      await settings.setString(_kType, null);
      await settings.setString(_kUrl, null);
      await settings.setString(_kUser, null);
    }
    _notify();
  }

  void _replaceClient(RouterIntegration c) {
    _client?.close();
    _client = c;
  }

  Future<void> refresh() async {
    final c = _client;
    if (c == null || refreshing) return;
    refreshing = true;
    _notify();
    try {
      final r = await c.read();
      reading = r;
      error = null;
      status = RouterStatus.connected;
      lastRefresh = r.at;
      await usageRepo.saveReading(c.id, r.at, r.perDevice, r.total);
      final now = DateTime.now();
      final (ts, te) = UsageMath.rangeBounds(UsageRange.today, now: now);
      final (ys, ye) = UsageMath.rangeBounds(UsageRange.yesterday, now: now);
      if (r.total != null) {
        totalToday = await usageRepo.totalUsage(c.id, ts, te, wraps32: r.totalIs32Bit);
        totalYesterday = await usageRepo.totalUsage(c.id, ys, ye, wraps32: r.totalIs32Bit);
      }
      if (r.capabilities.connectedDevices || r.perDevice.isNotEmpty) {
        final macs = {...r.devices.map((d) => d.mac), ...r.perDevice.keys};
        final byMac = {for (final d in r.devices) d.mac: d};
        final seen = <NetworkDevice>[];
        for (final mac in macs) {
          final d = byMac[mac];
          // Without an online flag, a device with a known IP is listed as present.
          final present = d?.online ?? (d?.ip != null);
          if (!present) continue;
          seen.add(NetworkDevice(
            networkKey: networkKey,
            ip: d?.ip ?? '—',
            mac: mac,
            hostname: (d?.hostname?.isNotEmpty ?? false) ? d!.hostname : null,
            vendor: oui?.vendorFor(mac),
            sources: {DiscoverySource.router},
            firstSeen: now,
            lastSeen: now,
            online: true,
          ));
        }
        final merged = await devicesRepo.mergeScan(networkKey, seen, source: 'router');
        final views = <RouterDeviceView>[];
        for (final d in merged) {
          PeriodUsage? t, y;
          if (r.capabilities.perDeviceTraffic && d.mac != null) {
            t = await usageRepo.deviceUsage(c.id, d.mac!, ts, te);
            y = await usageRepo.deviceUsage(c.id, d.mac!, ys, ye);
          }
          views.add(RouterDeviceView(d, t, y));
        }
        views.sort((a, b) {
          if (a.device.online != b.device.online) return a.device.online ? -1 : 1;
          return (b.today?.total ?? 0).compareTo(a.today?.total ?? 0);
        });
        devices = views;
      }
    } on RouterException catch (e) {
      error = e.message;
      status = e.message.startsWith('Login failed') ? RouterStatus.needsPassword : RouterStatus.error;
    } catch (e) {
      error = 'Could not read the router: $e';
      status = RouterStatus.error;
    } finally {
      refreshing = false;
      _notify();
    }
  }

  Future<PeriodUsage?> deviceUsage(String mac, DateTime start, DateTime end) async {
    final id = _client?.id;
    if (id == null) return null;
    return usageRepo.deviceUsage(id, mac, start, end);
  }

  Future<List<DeviceEvent>> events() => devicesRepo.events(networkKey: networkKey);

  Future<List<DeviceEvent>> eventsFor(NetworkDevice d) =>
      devicesRepo.events(networkKey: networkKey, identity: d.identity);

  /// Auto-refresh every minute while the router screen is visible.
  void setVisible(bool v) {
    _visible = v;
    _updateTimer();
  }

  void _updateTimer() {
    final want = _visible && _resumed && status == RouterStatus.connected;
    if (want && _timer == null) {
      _timer = Timer.periodic(const Duration(minutes: 1), (_) => refresh());
    } else if (!want) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    if (_resumed && status == RouterStatus.connected) refresh();
    _updateTimer();
  }

  Future<void> clearHistory() async {
    await usageRepo.clear();
    await refresh();
  }

  void _notify() {
    _updateTimer();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _client?.close();
    super.dispose();
  }
}
