export 'network_snapshot.dart';

/// A completed (or failed) speed test stored in history.
class SpeedTestResult {
  final int? id;
  final DateTime startedAt;
  final double? downloadMbps;
  final double? uploadMbps;
  final double? pingMs;
  final double? jitterMs;
  final Duration duration;
  final String serverName;
  final String? serverLocation;
  final String connectionType;
  final String? ssid;
  final int downloadedBytes;
  final int uploadedBytes;
  final String? error;

  const SpeedTestResult({
    this.id,
    required this.startedAt,
    required this.duration,
    required this.serverName,
    required this.connectionType,
    this.downloadMbps,
    this.uploadMbps,
    this.pingMs,
    this.jitterMs,
    this.serverLocation,
    this.ssid,
    this.downloadedBytes = 0,
    this.uploadedBytes = 0,
    this.error,
  });

  bool get isComplete => error == null && downloadMbps != null && uploadMbps != null;

  Map<String, Object?> toRow() => {
        'id': id,
        'started_at': startedAt.millisecondsSinceEpoch,
        'download_mbps': downloadMbps,
        'upload_mbps': uploadMbps,
        'ping_ms': pingMs,
        'jitter_ms': jitterMs,
        'duration_ms': duration.inMilliseconds,
        'server_name': serverName,
        'server_location': serverLocation,
        'connection_type': connectionType,
        'ssid': ssid,
        'downloaded_bytes': downloadedBytes,
        'uploaded_bytes': uploadedBytes,
        'error': error,
      };

  factory SpeedTestResult.fromRow(Map<String, Object?> r) => SpeedTestResult(
        id: r['id'] as int?,
        startedAt: DateTime.fromMillisecondsSinceEpoch(r['started_at'] as int),
        downloadMbps: (r['download_mbps'] as num?)?.toDouble(),
        uploadMbps: (r['upload_mbps'] as num?)?.toDouble(),
        pingMs: (r['ping_ms'] as num?)?.toDouble(),
        jitterMs: (r['jitter_ms'] as num?)?.toDouble(),
        duration: Duration(milliseconds: (r['duration_ms'] as int?) ?? 0),
        serverName: (r['server_name'] as String?) ?? '',
        serverLocation: r['server_location'] as String?,
        connectionType: (r['connection_type'] as String?) ?? '',
        ssid: r['ssid'] as String?,
        downloadedBytes: (r['downloaded_bytes'] as int?) ?? 0,
        uploadedBytes: (r['uploaded_bytes'] as int?) ?? 0,
        error: r['error'] as String?,
      );
}

/// How a discovered device was found. Used to explain data provenance.
class DiscoverySource {
  static const tcpProbe = 'tcp';
  static const arp = 'arp';
  static const ssdp = 'upnp';
  static const router = 'router';
  static const self = 'self';
  static const gateway = 'gateway';
}

/// A device seen on a local network (by scanning or from a router).
class NetworkDevice {
  final int? id;
  final String networkKey;
  final String ip;
  final String? mac;
  final String? hostname;
  final String? customName;
  final String? vendor;
  final String? model;
  final Set<String> sources;
  final DateTime firstSeen;
  final DateTime lastSeen;
  final bool online;
  final bool isNew;
  final List<int> openPorts;

  const NetworkDevice({
    this.id,
    required this.networkKey,
    required this.ip,
    required this.firstSeen,
    required this.lastSeen,
    this.mac,
    this.hostname,
    this.customName,
    this.vendor,
    this.model,
    this.sources = const {},
    this.online = false,
    this.isNew = false,
    this.openPorts = const [],
  });

  String get displayName {
    if (customName != null && customName!.isNotEmpty) return customName!;
    if (sources.contains(DiscoverySource.self)) return 'This phone';
    if (hostname != null && hostname!.isNotEmpty) return hostname!;
    if (model != null && model!.isNotEmpty) return model!;
    if (sources.contains(DiscoverySource.gateway)) return 'Router / gateway';
    if (vendor != null) return '$vendor device';
    return 'Unknown device';
  }

  /// Stable identity: MAC when Android lets us see it, otherwise IP.
  String get identity => mac != null ? 'mac:${mac!.toLowerCase()}' : 'ip:$ip';

  NetworkDevice copyWith({
    int? id,
    String? mac,
    String? hostname,
    String? customName,
    String? vendor,
    String? model,
    Set<String>? sources,
    DateTime? firstSeen,
    DateTime? lastSeen,
    bool? online,
    bool? isNew,
    List<int>? openPorts,
    String? ip,
  }) =>
      NetworkDevice(
        id: id ?? this.id,
        networkKey: networkKey,
        ip: ip ?? this.ip,
        mac: mac ?? this.mac,
        hostname: hostname ?? this.hostname,
        customName: customName ?? this.customName,
        vendor: vendor ?? this.vendor,
        model: model ?? this.model,
        sources: sources ?? this.sources,
        firstSeen: firstSeen ?? this.firstSeen,
        lastSeen: lastSeen ?? this.lastSeen,
        online: online ?? this.online,
        isNew: isNew ?? this.isNew,
        openPorts: openPorts ?? this.openPorts,
      );

  Map<String, Object?> toRow() => {
        'id': id,
        'network_key': networkKey,
        'identity': identity,
        'ip': ip,
        'mac': mac,
        'hostname': hostname,
        'custom_name': customName,
        'vendor': vendor,
        'model': model,
        'sources': sources.join(','),
        'first_seen': firstSeen.millisecondsSinceEpoch,
        'last_seen': lastSeen.millisecondsSinceEpoch,
        'open_ports': openPorts.join(','),
      };

  factory NetworkDevice.fromRow(Map<String, Object?> r, {bool online = false, bool isNew = false}) {
    final src = (r['sources'] as String?) ?? '';
    final ports = (r['open_ports'] as String?) ?? '';
    return NetworkDevice(
      id: r['id'] as int?,
      networkKey: r['network_key'] as String,
      ip: r['ip'] as String,
      mac: r['mac'] as String?,
      hostname: r['hostname'] as String?,
      customName: r['custom_name'] as String?,
      vendor: r['vendor'] as String?,
      model: r['model'] as String?,
      sources: src.isEmpty ? {} : src.split(',').toSet(),
      firstSeen: DateTime.fromMillisecondsSinceEpoch(r['first_seen'] as int),
      lastSeen: DateTime.fromMillisecondsSinceEpoch(r['last_seen'] as int),
      openPorts: ports.isEmpty ? [] : ports.split(',').map(int.parse).toList(),
      online: online,
      isNew: isNew,
    );
  }
}

/// Connection history entry for a device ("appeared" / "disappeared").
class DeviceEvent {
  final int? id;
  final String networkKey;
  final String identity;
  final String label;
  final String kind; // joined, left, new
  final String source; // scan or router
  final DateTime at;

  const DeviceEvent({
    this.id,
    required this.networkKey,
    required this.identity,
    required this.label,
    required this.kind,
    required this.source,
    required this.at,
  });

  Map<String, Object?> toRow() => {
        'id': id,
        'network_key': networkKey,
        'identity': identity,
        'label': label,
        'kind': kind,
        'source': source,
        'at': at.millisecondsSinceEpoch,
      };

  factory DeviceEvent.fromRow(Map<String, Object?> r) => DeviceEvent(
        id: r['id'] as int?,
        networkKey: r['network_key'] as String,
        identity: r['identity'] as String,
        label: r['label'] as String,
        kind: r['kind'] as String,
        source: r['source'] as String,
        at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
      );
}

/// Traffic recorded by the app itself from Android's TrafficStats counters
/// while the app is open. Tagged with the network that was active.
class UsageSample {
  final int? id;
  final DateTime start;
  final DateTime end;
  final int rxBytes;
  final int txBytes;
  final String networkType;
  final String? ssid;

  const UsageSample({
    this.id,
    required this.start,
    required this.end,
    required this.rxBytes,
    required this.txBytes,
    required this.networkType,
    this.ssid,
  });

  int get total => rxBytes + txBytes;

  Map<String, Object?> toRow() => {
        'id': id,
        'start_ms': start.millisecondsSinceEpoch,
        'end_ms': end.millisecondsSinceEpoch,
        'rx': rxBytes,
        'tx': txBytes,
        'network_type': networkType,
        'ssid': ssid,
      };

  factory UsageSample.fromRow(Map<String, Object?> r) => UsageSample(
        id: r['id'] as int?,
        start: DateTime.fromMillisecondsSinceEpoch(r['start_ms'] as int),
        end: DateTime.fromMillisecondsSinceEpoch(r['end_ms'] as int),
        rxBytes: r['rx'] as int,
        txBytes: r['tx'] as int,
        networkType: r['network_type'] as String,
        ssid: r['ssid'] as String?,
      );
}

/// One day (or bucket) of this phone's data usage.
class UsageBucket {
  final DateTime start;
  final DateTime end;
  final int wifiRx;
  final int wifiTx;
  final int? mobileRx;
  final int? mobileTx;

  const UsageBucket({
    required this.start,
    required this.end,
    required this.wifiRx,
    required this.wifiTx,
    this.mobileRx,
    this.mobileTx,
  });

  int get rx => wifiRx + (mobileRx ?? 0);
  int get tx => wifiTx + (mobileTx ?? 0);
  int get total => rx + tx;
  int get wifiTotal => wifiRx + wifiTx;
  int get mobileTotal => (mobileRx ?? 0) + (mobileTx ?? 0);
}

/// Cumulative traffic counters for one device as reported by a router.
class RouterUsageSnapshot {
  final String mac;
  final DateTime at;
  final int rxBytes; // download to the device
  final int txBytes; // upload from the device

  const RouterUsageSnapshot({required this.mac, required this.at, required this.rxBytes, required this.txBytes});

  Map<String, Object?> toRow(String routerId) => {
        'router_id': routerId,
        'mac': mac.toLowerCase(),
        'at': at.millisecondsSinceEpoch,
        'rx': rxBytes,
        'tx': txBytes,
      };

  factory RouterUsageSnapshot.fromRow(Map<String, Object?> r) => RouterUsageSnapshot(
        mac: r['mac'] as String,
        at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        rxBytes: r['rx'] as int,
        txBytes: r['tx'] as int,
      );
}

/// Usage derived from router counters for one device over a period.
class DeviceUsage {
  final int downloadBytes;
  final int uploadBytes;
  final bool complete; // false when we lacked a snapshot at the period start

  const DeviceUsage(this.downloadBytes, this.uploadBytes, {this.complete = true});

  int get total => downloadBytes + uploadBytes;
}
