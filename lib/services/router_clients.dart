import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'upnp.dart';

/// A client device as reported by the router itself.
class RouterClientDevice {
  final String mac;
  final String? ip;
  final String? hostname;
  final bool? online;
  const RouterClientDevice({required this.mac, this.ip, this.hostname, this.online});
}

class RouterCapabilities {
  final bool connectedDevices;
  final bool perDeviceTraffic;
  final bool totalTraffic;
  const RouterCapabilities({
    this.connectedDevices = false,
    this.perDeviceTraffic = false,
    this.totalTraffic = false,
  });
}

/// One read of the router's state.
class RouterReading {
  final String? name;
  final String? model;
  final String? firmware;
  final RouterCapabilities capabilities;
  final List<RouterClientDevice> devices;
  final Map<String, (int rx, int tx)> perDevice; // mac -> cumulative (download, upload)
  final (int rx, int tx)? total; // cumulative WAN counters
  final bool totalIs32Bit;
  final List<String> notes;
  final DateTime at;

  const RouterReading({
    required this.capabilities,
    required this.at,
    this.name,
    this.model,
    this.firmware,
    this.devices = const [],
    this.perDevice = const {},
    this.total,
    this.totalIs32Bit = false,
    this.notes = const [],
  });
}

class RouterException implements Exception {
  final String message;
  RouterException(this.message);
  @override
  String toString() => message;
}

abstract class RouterIntegration {
  String get kind;
  String get id;
  Future<RouterReading> read();
  void close();
}

// ----------------------------------------------------------------------------
// OpenWrt (LuCI / rpcd ubus JSON-RPC)
// ----------------------------------------------------------------------------

/// Talks to an OpenWrt router through its official ubus HTTP JSON-RPC API
/// (the same API the LuCI web interface uses). Credentials are those of the
/// router's admin account and are kept in memory only.
///
/// * Connected devices: luci-rpc getHostHints + getDHCPLeases, `ip neigh` for online state.
/// * Per-device traffic: requires the `nlbwmon` package (Bandwidth Monitor).
/// * Total traffic: WAN interface byte counters.
class OpenWrtClient implements RouterIntegration {
  OpenWrtClient({required this.baseUrl, required this.username, required String password, HttpClient? client})
      : _password = password,
        _http = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 5));

  final Uri baseUrl;
  final String username;
  final String _password;
  final HttpClient _http;
  String? _session;
  int _id = 1;

  @override
  String get kind => 'openwrt';

  @override
  String get id => 'openwrt:${baseUrl.host}';

  Uri get _endpoint => baseUrl.replace(path: '/ubus');

  Future<dynamic> _rpc(List<dynamic> params) async {
    final body = jsonEncode({'jsonrpc': '2.0', 'id': _id++, 'method': 'call', 'params': params});
    final HttpClientResponse res;
    try {
      final req = await _http.postUrl(_endpoint).timeout(const Duration(seconds: 6));
      req.headers.contentType = ContentType.json;
      final bytes = utf8.encode(body);
      req.contentLength = bytes.length;
      req.add(bytes);
      res = await req.close().timeout(const Duration(seconds: 10));
    } on SocketException catch (e) {
      throw RouterException('Router not reachable at ${baseUrl.host} (${e.osError?.message ?? e.message}).');
    } on TimeoutException {
      throw RouterException('The router did not respond in time.');
    } on HandshakeException {
      throw RouterException('Secure connection to the router failed. Try http:// for a local router.');
    }
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode == 404) {
      throw RouterException('This router does not expose the OpenWrt ubus API (HTTP 404).');
    }
    if (res.statusCode != 200) throw RouterException('Router returned HTTP ${res.statusCode}.');
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      throw RouterException('Unexpected reply from the router (not an OpenWrt ubus API).');
    }
    return parseUbusResult(json);
  }

  /// Returns the data object of a ubus reply, or throws a RouterException.
  static dynamic parseUbusResult(Map<String, dynamic> json) {
    if (json['error'] != null) {
      final err = json['error'] as Map;
      final code = err['code'];
      if (code == -32002) throw RouterException('Access denied by the router.');
      throw RouterException('Router error: ${err['message']}');
    }
    final r = json['result'];
    if (r is List && r.isNotEmpty) {
      final code = r[0] as int;
      if (code == 0) return r.length > 1 ? r[1] : null;
      if (code == 6) throw RouterException('Permission denied for this request.');
      throw RouterException('Router request failed (ubus code $code).');
    }
    return null;
  }

  Future<void> login() async {
    final r = await _rpc([
      '00000000000000000000000000000000',
      'session',
      'login',
      {'username': username, 'password': _password},
    ]).catchError((Object e) {
      if (e is RouterException && e.message.contains('Permission')) {
        throw RouterException('Login failed: wrong username or password.');
      }
      throw e;
    });
    final s = (r as Map?)?['ubus_rpc_session'] as String?;
    if (s == null) throw RouterException('Login failed: wrong username or password.');
    _session = s;
  }

  Future<dynamic> _call(String object, String method, [Map<String, dynamic> args = const {}]) async {
    if (_session == null) await login();
    try {
      return await _rpc([_session, object, method, args]);
    } on RouterException catch (e) {
      // Session expired: log in again once.
      if (e.message.startsWith('Access denied')) {
        await login();
        return _rpc([_session, object, method, args]);
      }
      rethrow;
    }
  }

  Future<String?> _exec(String command, List<String> params) async {
    try {
      final r = await _call('file', 'exec', {'command': command, 'params': params});
      if (r is Map && r['code'] == 0) return r['stdout'] as String?;
      return null;
    } on RouterException {
      return null;
    }
  }

  @override
  Future<RouterReading> read() async {
    final notes = <String>[];
    String? name, model, firmware;
    try {
      final b = await _call('system', 'board') as Map?;
      name = b?['hostname'] as String?;
      model = b?['model'] as String?;
      firmware = ((b?['release'] as Map?)?['description']) as String?;
    } on RouterException catch (e) {
      if (e.message.startsWith('Login failed')) rethrow;
      notes.add('Router details unavailable: ${e.message}');
    }

    // Connected devices.
    final byMac = <String, RouterClientDevice>{};
    var devicesOk = false;
    try {
      final hints = await _call('luci-rpc', 'getHostHints') as Map?;
      if (hints != null) {
        devicesOk = true;
        hints.forEach((mac, v) {
          final m = v as Map;
          final ips = (m['ipaddrs'] as List?)?.cast<String>() ?? const <String>[];
          byMac[(mac as String).toLowerCase()] = RouterClientDevice(
            mac: mac.toLowerCase(),
            ip: ips.isEmpty ? null : ips.first,
            hostname: m['name'] as String?,
          );
        });
      }
    } on RouterException {
      notes.add('Host list (luci-rpc) not available on this router.');
    }
    try {
      final leases = await _call('luci-rpc', 'getDHCPLeases') as Map?;
      for (final l in (leases?['dhcp_leases'] as List?) ?? const []) {
        final m = l as Map;
        final mac = (m['macaddr'] as String?)?.toLowerCase();
        if (mac == null) continue;
        devicesOk = true;
        final prev = byMac[mac];
        byMac[mac] = RouterClientDevice(
          mac: mac,
          ip: prev?.ip ?? m['ipaddr'] as String?,
          hostname: (m['hostname'] as String?) ?? prev?.hostname,
        );
      }
    } on RouterException {
      // Optional.
    }
    final neigh = await _exec('/sbin/ip', ['-4', 'neigh', 'show']);
    if (neigh != null) {
      final states = parseIpNeigh(neigh);
      for (final e in byMac.entries.toList()) {
        final st = states[e.key];
        byMac[e.key] = RouterClientDevice(
          mac: e.key,
          ip: e.value.ip,
          hostname: e.value.hostname,
          online: st == null ? false : (st == 'REACHABLE' || st == 'DELAY' || st == 'PROBE' || st == 'STALE'),
        );
      }
    } else {
      notes.add('Online/offline state unavailable (file exec not permitted for this account).');
    }

    // Per-device traffic via nlbwmon.
    var perDevice = <String, (int, int)>{};
    final nlbw = await _exec('/usr/sbin/nlbw', ['-c', 'json', '-g', 'mac']);
    if (nlbw != null && nlbw.trim().isNotEmpty) {
      try {
        perDevice = parseNlbwJson(nlbw);
      } on FormatException {
        notes.add('Could not read Bandwidth Monitor (nlbwmon) data.');
      }
    } else {
      notes.add('Per-device traffic needs the OpenWrt "nlbwmon" (Bandwidth Monitor) package.');
    }

    // WAN totals.
    (int, int)? total;
    try {
      final st = await _call('network.interface.wan', 'status') as Map?;
      final dev = (st?['l3_device'] ?? st?['device']) as String?;
      if (dev != null) {
        final ds = await _call('network.device', 'status', {'name': dev}) as Map?;
        final stats = ds?['statistics'] as Map?;
        if (stats != null) total = ((stats['rx_bytes'] as num).toInt(), (stats['tx_bytes'] as num).toInt());
      }
    } on RouterException {
      notes.add('WAN traffic counters unavailable (no interface named "wan").');
    }

    return RouterReading(
      name: name,
      model: model,
      firmware: firmware,
      capabilities: RouterCapabilities(
        connectedDevices: devicesOk,
        perDeviceTraffic: perDevice.isNotEmpty,
        totalTraffic: total != null,
      ),
      devices: byMac.values.toList(),
      perDevice: perDevice,
      total: total,
      notes: notes,
      at: DateTime.now(),
    );
  }

  /// Parses `nlbw -c json -g mac` output into mac -> (rx_bytes, tx_bytes).
  static Map<String, (int, int)> parseNlbwJson(String text) {
    final j = jsonDecode(text);
    if (j is! Map) throw const FormatException('nlbw: not an object');
    final cols = (j['columns'] as List).cast<String>();
    final iMac = cols.indexOf('mac');
    final iRx = cols.indexOf('rx_bytes');
    final iTx = cols.indexOf('tx_bytes');
    if (iMac < 0 || iRx < 0 || iTx < 0) throw const FormatException('nlbw: missing columns');
    final out = <String, (int, int)>{};
    for (final row in (j['data'] as List)) {
      final r = row as List;
      final mac = (r[iMac] as String).toLowerCase();
      final prev = out[mac];
      final rx = (r[iRx] as num).toInt();
      final tx = (r[iTx] as num).toInt();
      out[mac] = prev == null ? (rx, tx) : (prev.$1 + rx, prev.$2 + tx);
    }
    return out;
  }

  /// Parses `ip neigh show` into mac -> state.
  static Map<String, String> parseIpNeigh(String text) {
    final out = <String, String>{};
    for (final line in const LineSplitter().convert(text)) {
      final p = line.trim().split(RegExp(r'\s+'));
      final i = p.indexOf('lladdr');
      if (i < 0 || i + 1 >= p.length) continue;
      out[p[i + 1].toLowerCase()] = p.last.toUpperCase();
    }
    return out;
  }

  @override
  void close() => _http.close(force: true);
}

// ----------------------------------------------------------------------------
// UPnP Internet Gateway Device (no login; most consumer routers)
// ----------------------------------------------------------------------------

/// Reads what the UPnP IGD standard allows: router name/model and total
/// WAN byte counters. UPnP IGD has no per-device traffic or client list.
class UpnpIgdClient implements RouterIntegration {
  UpnpIgdClient({required this.location, required this.description, UpnpHttp? http})
      : _http = http ?? UpnpHttp();

  final Uri location;
  final UpnpDescription description;
  final UpnpHttp _http;

  @override
  String get kind => 'upnp';

  @override
  String get id => 'upnp:${location.host}';

  /// Finds the IGD that matches the current gateway.
  static Future<UpnpIgdClient?> discover(String gatewayIp) async {
    final http = UpnpHttp();
    final responses = <SsdpResponse>[
      ...await SsdpClient().search(st: 'urn:schemas-upnp-org:device:InternetGatewayDevice:1'),
    ];
    if (responses.isEmpty) {
      responses.addAll(await SsdpClient().search(st: 'urn:schemas-upnp-org:device:InternetGatewayDevice:2'));
    }
    for (final r in responses) {
      if (r.from.address != gatewayIp || r.location == null) continue;
      final loc = Uri.tryParse(r.location!);
      if (loc == null) continue;
      final d = await http.describe(loc);
      if (d != null && d.wanCommonInterfaceConfig != null) {
        return UpnpIgdClient(location: loc, description: d, http: http);
      }
    }
    http.close();
    return null;
  }

  @override
  Future<RouterReading> read() async {
    final ctl = description.wanCommonInterfaceConfig;
    final st = description.wanCommonServiceType;
    (int, int)? total;
    var is32 = true;
    final notes = <String>[
      'UPnP gives total router traffic only. Connected devices and per-device usage need a router with an admin API (e.g. OpenWrt).',
    ];
    if (ctl != null && st != null) {
      try {
        // AVM FRITZ!Box exposes 64-bit counters via GetAddonInfos.
        final addon = await _http.soap(ctl, st, 'GetAddonInfos');
        final rx64 = int.tryParse(addon['NewX_AVM_DE_TotalBytesReceived64'] ?? '');
        final tx64 = int.tryParse(addon['NewX_AVM_DE_TotalBytesSent64'] ?? '');
        if (rx64 != null && tx64 != null) {
          total = (rx64, tx64);
          is32 = false;
        }
      } catch (_) {}
      if (total == null) {
        try {
          final rx = await _http.soap(ctl, st, 'GetTotalBytesReceived');
          final tx = await _http.soap(ctl, st, 'GetTotalBytesSent');
          final r = int.tryParse(rx['NewTotalBytesReceived'] ?? '');
          final t = int.tryParse(tx['NewTotalBytesSent'] ?? '');
          if (r != null && t != null) total = (r, t);
        } catch (e) {
          notes.add('The router did not return traffic counters ($e).');
        }
      }
    }
    if (total != null && is32) {
      notes.add('This router reports 32-bit counters that wrap every 4.3 GB; the app corrects for one wrap between readings.');
    }
    return RouterReading(
      name: description.friendlyName,
      model: [description.manufacturer, description.modelName, description.modelNumber]
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .join(' '),
      capabilities: RouterCapabilities(totalTraffic: total != null),
      total: total,
      totalIs32Bit: is32,
      notes: notes,
      at: DateTime.now(),
    );
  }

  @override
  void close() => _http.close();
}
