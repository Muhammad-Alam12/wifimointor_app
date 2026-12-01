import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/models/models.dart';
import '../state/router_controller.dart';

/// Builds CSV usage reports and hands them to the Android share sheet.
/// Reports are created only when the user asks; nothing is uploaded.
class ReportService {
  static final _ts = DateFormat('yyyy-MM-dd HH:mm');

  static String _csv(List<List<Object?>> rows) => rows
      .map((r) => r.map((c) {
            final s = c?.toString() ?? '';
            return (s.contains(',') || s.contains('"') || s.contains('\n')) ? '"${s.replaceAll('"', '""')}"' : s;
          }).join(','))
      .join('\n');

  static String phoneUsageCsv(List<UsageBucket> buckets, List<UsageSample> samples, {required String source}) {
    final rows = <List<Object?>>[
      ['# This phone\'s data usage', 'source: $source'],
      ['period_start', 'period_end', 'wifi_download_bytes', 'wifi_upload_bytes', 'mobile_download_bytes', 'mobile_upload_bytes', 'total_bytes'],
      for (final b in buckets)
        [_ts.format(b.start), _ts.format(b.end), b.wifiRx, b.wifiTx, b.mobileRx ?? '', b.mobileTx ?? '', b.total],
      [],
      ['# Sessions recorded by the app while open'],
      ['start', 'end', 'download_bytes', 'upload_bytes', 'total_bytes', 'network_type', 'wifi_network'],
      for (final s in samples) [_ts.format(s.start), _ts.format(s.end), s.rxBytes, s.txBytes, s.total, s.networkType, s.ssid ?? ''],
    ];
    return _csv(rows);
  }

  static String devicesCsv(List<NetworkDevice> devices, List<DeviceEvent> events) {
    final rows = <List<Object?>>[
      ['# Devices discovered on the local network (scan is not guaranteed to be complete)'],
      ['name', 'ip', 'mac', 'manufacturer', 'status', 'first_seen', 'last_seen', 'found_by'],
      for (final d in devices)
        [d.displayName, d.ip, d.mac ?? '', d.vendor ?? '', d.online ? 'online' : 'offline', _ts.format(d.firstSeen), _ts.format(d.lastSeen), d.sources.join(' ')],
      [],
      ['# Connection history'],
      ['time', 'device', 'event', 'source'],
      for (final e in events) [_ts.format(e.at), e.label, e.kind, e.source],
    ];
    return _csv(rows);
  }

  static String routerCsv(RouterController r) {
    final rows = <List<Object?>>[
      ['# Router usage report', r.reading?.name ?? '', r.reading?.model ?? ''],
      ['# Source: router statistics read by the app; daily values cover the time between app readings.'],
      ['total_today_download', r.totalToday?.rx ?? '', 'total_today_upload', r.totalToday?.tx ?? ''],
      ['total_yesterday_download', r.totalYesterday?.rx ?? '', 'total_yesterday_upload', r.totalYesterday?.tx ?? ''],
      [],
      ['device', 'ip', 'mac', 'status', 'today_download', 'today_upload', 'yesterday_download', 'yesterday_upload'],
      for (final v in r.devices)
        [
          v.device.displayName,
          v.device.ip,
          v.device.mac ?? '',
          v.device.online ? 'online' : 'offline',
          v.today?.rx ?? '',
          v.today?.tx ?? '',
          v.yesterday?.rx ?? '',
          v.yesterday?.tx ?? '',
        ],
    ];
    return _csv(rows);
  }

  static String speedCsv(List<SpeedTestResult> list) => _csv([
        ['time', 'download_mbps', 'upload_mbps', 'ping_ms', 'jitter_ms', 'duration_s', 'server', 'connection', 'wifi_network'],
        for (final r in list)
          [
            _ts.format(r.startedAt),
            r.downloadMbps?.toStringAsFixed(2),
            r.uploadMbps?.toStringAsFixed(2),
            r.pingMs?.toStringAsFixed(1),
            r.jitterMs?.toStringAsFixed(1),
            (r.duration.inMilliseconds / 1000).toStringAsFixed(1),
            r.serverLocation ?? r.serverName,
            r.connectionType,
            r.ssid ?? '',
          ],
      ]);

  static Future<void> share(String name, String csv) async {
    final dir = await getTemporaryDirectory();
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    final f = File('${dir.path}/${name}_$stamp.csv');
    await f.writeAsString(csv);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(f.path, mimeType: 'text/csv')],
      subject: 'WiFi Monitor report',
    ));
  }
}
