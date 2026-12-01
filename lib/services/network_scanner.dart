import 'dart:async';
import 'dart:io';

import '../data/models/models.dart';
import 'native_bridge.dart';
import 'oui_lookup.dart';
import 'upnp.dart';

/// IPv4 helpers.
class Ipv4 {
  Ipv4._();

  static int? toInt(String ip) {
    final p = ip.split('.');
    if (p.length != 4) return null;
    var v = 0;
    for (final s in p) {
      final n = int.tryParse(s);
      if (n == null || n < 0 || n > 255) return null;
      v = (v << 8) | n;
    }
    return v;
  }

  static String fromInt(int v) => '${(v >> 24) & 255}.${(v >> 16) & 255}.${(v >> 8) & 255}.${v & 255}';

  static bool isLanPrivate(String ip) {
    final v = toInt(ip);
    if (v == null) return false;
    return (v >> 24) == 10 || ((v >> 20) == 0xAC1) || ((v >> 16) == 0xC0A8);
  }

  /// Hosts to scan for [ip]/[prefix]. Networks larger than /24 are limited to
  /// the phone's own /24 so a scan stays short and polite; [truncated] reports it.
  static ({List<String> hosts, bool truncated, String cidr}) scanRange(String ip, int prefix) {
    final v = toInt(ip)!;
    var p = prefix;
    var truncated = false;
    if (p < 24) {
      p = 24;
      truncated = true;
    }
    if (p > 30) p = 30;
    final mask = p == 0 ? 0 : (0xFFFFFFFF << (32 - p)) & 0xFFFFFFFF;
    final network = v & mask;
    final broadcast = network | (~mask & 0xFFFFFFFF);
    final hosts = <String>[];
    for (var h = network + 1; h < broadcast; h++) {
      hosts.add(fromInt(h));
    }
    return (hosts: hosts, truncated: truncated, cidr: '${fromInt(network)}/$p');
  }
}

class ScanProgress {
  final int probed;
  final int total;
  final int found;
  final String stage;
  const ScanProgress(this.probed, this.total, this.found, this.stage);
  double get fraction => total == 0 ? 0 : probed / total;
}

class ScanResult {
  final List<NetworkDevice> devices;
  final String cidr;
  final bool rangeTruncated;
  final bool arpAvailable;
  final bool multicastUsed;
  final Duration duration;
  final List<String> limitations;
  const ScanResult({
    required this.devices,
    required this.cidr,
    required this.rangeTruncated,
    required this.arpAvailable,
    required this.multicastUsed,
    required this.duration,
    required this.limitations,
  });
}

class _Found {
  final String ip;
  String? mac;
  String? hostname;
  String? vendor;
  String? model;
  final Set<String> sources = {};
  final Set<int> ports = {};
  _Found(this.ip);
}

/// Discovers devices on the phone's own Wi-Fi subnet using techniques an
/// ordinary Android app is allowed to use:
///  * TCP connection probes to a few common ports (a refused connection still
///    proves the host exists),
///  * the kernel ARP cache when Android exposes it (usually only Android 9 and older),
///  * UPnP/SSDP announcements (TVs, speakers, printers, routers),
///  * reverse DNS names served by the router.
/// No packets are sniffed and no other device's traffic is read.
class NetworkScanner {
  NetworkScanner(this.platform, this.oui);
  final NetworkPlatform platform;
  final OuiLookup? oui;

  static const probePorts = [80, 443, 445, 62078, 22, 8080];
  static const _probeTimeout = Duration(milliseconds: 400);
  static const _concurrency = 48;

  bool _cancelled = false;
  void cancel() => _cancelled = true;

  Future<ScanResult> scan({
    required NetworkSnapshot net,
    required void Function(ScanProgress) onProgress,
  }) async {
    _cancelled = false;
    final sw = Stopwatch()..start();
    final ip = net.ipv4;
    if (!net.onWifi && net.transport != 'ethernet') {
      throw StateError('Connect to a Wi-Fi network to scan for devices.');
    }
    if (ip == null || !Ipv4.isLanPrivate(ip)) {
      throw StateError('This network does not use a private local address range, so it cannot be scanned.');
    }
    final range = Ipv4.scanRange(ip, net.prefixLength ?? 24);
    final found = <String, _Found>{};
    _Found f(String a) => found.putIfAbsent(a, () => _Found(a));

    f(ip).sources.add(DiscoverySource.self);
    if (net.gateway != null) f(net.gateway!).sources.add(DiscoverySource.gateway);

    // 1. SSDP in parallel with probing.
    final multicast = await platform.acquireMulticastLock();
    final ssdpFuture = SsdpClient().search(listen: const Duration(seconds: 4));

    // 2. TCP probes.
    var probed = 0;
    final queue = [...range.hosts]..remove(ip);
    final total = queue.length;
    onProgress(ScanProgress(0, total, found.length, 'Probing hosts'));
    Future<void> worker() async {
      while (queue.isNotEmpty && !_cancelled) {
        final host = queue.removeLast();
        final port = await probeHost(host);
        if (port != null) {
          final d = f(host);
          d.sources.add(DiscoverySource.tcpProbe);
          if (port > 0) d.ports.add(port);
        }
        probed++;
        if (probed % 4 == 0 || queue.isEmpty) {
          onProgress(ScanProgress(probed, total, found.length, 'Probing hosts'));
        }
      }
    }

    await Future.wait(List.generate(_concurrency, (_) => worker()));

    // 3. ARP cache (gives MAC addresses on older Android versions only).
    onProgress(ScanProgress(probed, total, found.length, 'Reading neighbour table'));
    final arp = await platform.readArpTable();
    final subnetHosts = range.hosts.toSet();
    for (final e in arp.entries) {
      if (!subnetHosts.contains(e.ip)) continue;
      final d = f(e.ip);
      d.sources.add(DiscoverySource.arp);
      d.mac = e.mac.toLowerCase();
    }

    // 4. UPnP descriptions.
    onProgress(ScanProgress(probed, total, found.length, 'Listening for UPnP devices'));
    final ssdp = await ssdpFuture;
    if (multicast) await platform.releaseMulticastLock();
    final http = UpnpHttp();
    final locations = <String, Uri>{};
    for (final r in ssdp) {
      if (!subnetHosts.contains(r.from.address)) continue;
      f(r.from.address).sources.add(DiscoverySource.ssdp);
      final loc = r.location == null ? null : Uri.tryParse(r.location!);
      if (loc != null && loc.host == r.from.address) locations.putIfAbsent(r.from.address, () => loc);
    }
    await Future.wait(locations.entries.map((e) async {
      final desc = await http.describe(e.value);
      if (desc == null) return;
      final d = f(e.key);
      d.hostname ??= desc.friendlyName;
      d.model = [desc.manufacturer, desc.modelName].whereType<String>().where((s) => s.isNotEmpty).join(' ');
      if (d.model!.isEmpty) d.model = null;
      d.vendor ??= desc.manufacturer;
    }));
    http.close();

    // 5. Reverse DNS (many routers resolve DHCP host names).
    onProgress(ScanProgress(probed, total, found.length, 'Resolving names'));
    final rdnsQueue = found.keys.toList();
    Future<void> rdnsWorker() async {
      while (rdnsQueue.isNotEmpty && !_cancelled) {
        final a = rdnsQueue.removeLast();
        try {
          final r = await InternetAddress(a).reverse().timeout(const Duration(milliseconds: 1500));
          final name = cleanHostname(r.host);
          if (name != null && name != a) found[a]!.hostname ??= name;
        } catch (_) {}
      }
    }

    await Future.wait(List.generate(8, (_) => rdnsWorker()));

    // 6. Vendor from MAC (only for globally-assigned MACs).
    for (final d in found.values) {
      if (d.mac != null) d.vendor ??= oui?.vendorFor(d.mac);
    }

    final now = DateTime.now();
    final devices = found.values
        .map((d) => NetworkDevice(
              networkKey: net.networkKey,
              ip: d.ip,
              mac: d.mac,
              hostname: d.hostname,
              vendor: d.vendor,
              model: d.model,
              sources: d.sources,
              openPorts: d.ports.toList()..sort(),
              firstSeen: now,
              lastSeen: now,
              online: true,
            ))
        .toList();

    final limits = <String>[
      'Devices that ignore network probes (many phones in sleep, IoT devices with firewalls) may not appear.',
      if (!arp.available)
        'Android does not allow apps to read the neighbour (ARP) table on this version, so MAC addresses and manufacturers are usually unavailable.',
      if (range.truncated) 'Your network is larger than 254 addresses; only ${range.cidr} was scanned.',
      if (!multicast) 'Multicast discovery was unavailable, so UPnP devices may be missing.',
      'For a complete list of connected devices, connect a supported router in Router monitoring.',
    ];
    return ScanResult(
      devices: devices,
      cidr: range.cidr,
      rangeTruncated: range.truncated,
      arpAvailable: arp.available,
      multicastUsed: multicast,
      duration: sw.elapsed,
      limitations: limits,
    );
  }

  /// Returns the open port, 0 when the host refused (but exists), or null.
  static Future<int?> probeHost(String host) async {
    for (final port in probePorts) {
      try {
        final s = await Socket.connect(host, port, timeout: _probeTimeout);
        s.destroy();
        return port;
      } on SocketException catch (e) {
        final code = e.osError?.errorCode;
        // ECONNREFUSED (111 on Linux/Android): host answered with RST.
        if (code == 111 || code == 61) return 0;
        // EHOSTUNREACH / timeouts: try next port only if it timed out quickly.
        if (code == 113 || code == 101) return null;
      } catch (_) {}
    }
    return null;
  }

  static String? cleanHostname(String host) {
    var h = host.trim();
    if (h.isEmpty || Ipv4.toInt(h) != null) return null;
    for (final s in const ['.lan', '.local', '.home', '.localdomain', '.home.arpa', '.router']) {
      if (h.toLowerCase().endsWith(s)) h = h.substring(0, h.length - s.length);
    }
    return h.isEmpty ? null : h;
  }
}
