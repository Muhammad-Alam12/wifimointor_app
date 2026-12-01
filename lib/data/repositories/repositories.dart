import 'package:sqflite/sqflite.dart';

import '../db/app_database.dart';
import '../models/models.dart';
import 'counter_math.dart';

export 'counter_math.dart';

class SpeedTestRepository {
  SpeedTestRepository(this._db);
  final AppDatabase _db;

  Future<int> save(SpeedTestResult r) => _db.db.insert('speed_tests', r.toRow()..remove('id'));

  Future<List<SpeedTestResult>> history({int limit = 100}) async {
    final rows = await _db.db.query('speed_tests', orderBy: 'started_at DESC', limit: limit);
    return rows.map(SpeedTestResult.fromRow).toList();
  }

  Future<void> delete(int id) => _db.db.delete('speed_tests', where: 'id = ?', whereArgs: [id]);
  Future<void> clear() => _db.db.delete('speed_tests');
}

/// Stores devices seen by scans and by router integrations, plus their
/// connection history (appeared / disappeared events).
class DeviceRepository {
  DeviceRepository(this._db);
  final AppDatabase _db;

  Future<List<NetworkDevice>> devicesFor(String networkKey) async {
    final rows = await _db.db.query('devices',
        where: 'network_key = ?', whereArgs: [networkKey], orderBy: 'last_seen DESC');
    return rows.map((r) => NetworkDevice.fromRow(r)).toList();
  }

  Future<List<String>> knownNetworks() async {
    final rows = await _db.db.rawQuery('SELECT DISTINCT network_key FROM devices');
    return rows.map((r) => r['network_key'] as String).toList();
  }

  /// Merges a scan result into history. Returns the merged list for the
  /// network, with [NetworkDevice.online] and [NetworkDevice.isNew] set.
  Future<List<NetworkDevice>> mergeScan(String networkKey, List<NetworkDevice> seen,
      {required String source}) async {
    final now = DateTime.now();
    final existing = {for (final d in await devicesFor(networkKey)) d.identity: d};
    // An IP-only identity may later gain a MAC (router) — match by IP too.
    final byIp = {for (final d in existing.values) d.ip: d};
    final hadHistory = existing.isNotEmpty;
    final last = await _db.db.rawQuery(
        'SELECT MAX(at) AS m FROM scan_runs WHERE network_key = ? AND source = ?', [networkKey, source]);
    final lastRun = last.first['m'] as int?;
    bool wasOnline(NetworkDevice d) => lastRun != null && d.lastSeen.millisecondsSinceEpoch >= lastRun;
    final seenIds = <String>{};
    final batch = _db.db.batch();
    final merged = <String, NetworkDevice>{};
    for (final s in seen) {
      final ipMatch = byIp[s.ip];
      // Same IP and no conflicting MAC: treat as the same device (e.g. it gained a MAC).
      final prev = existing[s.identity] ??
          ((ipMatch != null && (s.mac == null || ipMatch.mac == null)) ? ipMatch : null);
      final id = prev?.identity ?? s.identity;
      seenIds.add(id);
      final d = (prev ?? s).copyWith(
        ip: s.ip,
        mac: s.mac ?? prev?.mac,
        hostname: s.hostname ?? prev?.hostname,
        vendor: s.vendor ?? prev?.vendor,
        model: s.model ?? prev?.model,
        sources: {...?prev?.sources, ...s.sources},
        openPorts: s.openPorts.isNotEmpty ? s.openPorts : prev?.openPorts,
        firstSeen: prev?.firstSeen ?? now,
        lastSeen: now,
        online: true,
        isNew: prev == null && hadHistory,
      );
      merged[id] = d;
      if (prev != null && prev.identity != d.identity) {
        batch.delete('devices',
            where: 'network_key = ? AND identity = ?', whereArgs: [networkKey, prev.identity]);
      }
      final row = d.toRow()..remove('id');
      batch.insert('devices', row, conflictAlgorithm: ConflictAlgorithm.replace);
      if (prev == null) {
        batch.insert('device_events', DeviceEvent(
          networkKey: networkKey, identity: d.identity, label: d.displayName,
          kind: hadHistory ? 'new' : 'joined', source: source, at: now).toRow()..remove('id'));
      } else if (!wasOnline(prev)) {
        batch.insert('device_events', DeviceEvent(
          networkKey: networkKey, identity: d.identity, label: d.displayName,
          kind: 'joined', source: source, at: now).toRow()..remove('id'));
      }
    }
    for (final e in existing.values) {
      if (seenIds.contains(e.identity)) continue;
      merged[e.identity] = e.copyWith(online: false);
      if (wasOnline(e)) {
        batch.insert('device_events', DeviceEvent(
          networkKey: networkKey, identity: e.identity, label: e.displayName,
          kind: 'left', source: source, at: now).toRow()..remove('id'));
      }
    }
    batch.insert('scan_runs', {'network_key': networkKey, 'source': source, 'at': now.millisecondsSinceEpoch});
    await batch.commit(noResult: true);
    final list = merged.values.toList()
      ..sort((a, b) {
        if (a.online != b.online) return a.online ? -1 : 1;
        return _ipSortKey(a.ip).compareTo(_ipSortKey(b.ip));
      });
    return list;
  }

  Future<void> rename(NetworkDevice d, String? name) => _db.db.update(
        'devices',
        {'custom_name': (name == null || name.trim().isEmpty) ? null : name.trim()},
        where: 'network_key = ? AND identity = ?',
        whereArgs: [d.networkKey, d.identity],
      );

  Future<List<DeviceEvent>> events({String? networkKey, String? identity, int limit = 200}) async {
    final where = <String>[];
    final args = <Object>[];
    if (networkKey != null) {
      where.add('network_key = ?');
      args.add(networkKey);
    }
    if (identity != null) {
      where.add('identity = ?');
      args.add(identity);
    }
    final rows = await _db.db.query('device_events',
        where: where.isEmpty ? null : where.join(' AND '),
        whereArgs: args.isEmpty ? null : args,
        orderBy: 'at DESC',
        limit: limit);
    return rows.map(DeviceEvent.fromRow).toList();
  }

  Future<void> clear() async {
    await _db.db.delete('devices');
    await _db.db.delete('device_events');
    await _db.db.delete('scan_runs');
  }

  static int _ipSortKey(String ip) {
    final p = ip.split('.');
    if (p.length != 4) return 0;
    return p.fold(0, (v, s) => (v << 8) | (int.tryParse(s) ?? 0));
  }
}

/// Usage recorded by the app (TrafficStats deltas while open).
class UsageRepository {
  UsageRepository(this._db);
  final AppDatabase _db;

  Future<void> add(UsageSample s) => _db.db.insert('usage_samples', s.toRow()..remove('id'));

  Future<List<UsageSample>> samples(DateTime start, DateTime end) async {
    final rows = await _db.db.query('usage_samples',
        where: 'start_ms >= ? AND start_ms < ?',
        whereArgs: [start.millisecondsSinceEpoch, end.millisecondsSinceEpoch],
        orderBy: 'start_ms DESC');
    return rows.map(UsageSample.fromRow).toList();
  }

  Future<void> clear() => _db.db.delete('usage_samples');

  /// Prunes samples older than [keep] to bound database size.
  Future<void> prune({Duration keep = const Duration(days: 400)}) => _db.db.delete('usage_samples',
      where: 'start_ms < ?', whereArgs: [DateTime.now().subtract(keep).millisecondsSinceEpoch]);
}

/// Router counter snapshots, used to compute per-device and total usage per day.
class RouterUsageRepository {
  RouterUsageRepository(this._db);
  final AppDatabase _db;

  Future<void> saveReading(String routerId, DateTime at, Map<String, (int, int)> perDevice, (int, int)? total) async {
    final b = _db.db.batch();
    perDevice.forEach((mac, v) {
      b.insert('router_usage',
          RouterUsageSnapshot(mac: mac, at: at, rxBytes: v.$1, txBytes: v.$2).toRow(routerId));
    });
    if (total != null) {
      b.insert('router_totals', {'router_id': routerId, 'at': at.millisecondsSinceEpoch, 'rx': total.$1, 'tx': total.$2});
    }
    await b.commit(noResult: true);
  }

  Future<List<CounterReading>> _readings(String table, String routerId, DateTime start, DateTime end,
      {String? mac}) async {
    final where = StringBuffer('router_id = ? AND at <= ?');
    final args = <Object>[routerId, end.millisecondsSinceEpoch];
    if (mac != null) {
      where.write(' AND mac = ?');
      args.add(mac.toLowerCase());
    }
    // Readings in range plus the last one before it (baseline).
    final inRange = await _db.db.query(table,
        where: '$where AND at >= ?', whereArgs: [...args, start.millisecondsSinceEpoch], orderBy: 'at');
    final before = await _db.db.query(table,
        where: '$where AND at < ?', whereArgs: [...args, start.millisecondsSinceEpoch], orderBy: 'at DESC', limit: 1);
    return [...before, ...inRange]
        .map((r) => CounterReading(DateTime.fromMillisecondsSinceEpoch(r['at'] as int), r['rx'] as int, r['tx'] as int))
        .toList();
  }

  Future<PeriodUsage> deviceUsage(String routerId, String mac, DateTime start, DateTime end) async =>
      CounterMath.usage(await _readings('router_usage', routerId, start, end, mac: mac), start, end);

  Future<PeriodUsage> totalUsage(String routerId, DateTime start, DateTime end, {bool wraps32 = false}) async =>
      CounterMath.usage(await _readings('router_totals', routerId, start, end), start, end, wraps32: wraps32);

  Future<void> clear() async {
    await _db.db.delete('router_usage');
    await _db.db.delete('router_totals');
  }

  Future<void> prune({Duration keep = const Duration(days: 120)}) async {
    final cut = DateTime.now().subtract(keep).millisecondsSinceEpoch;
    await _db.db.delete('router_usage', where: 'at < ?', whereArgs: [cut]);
    await _db.db.delete('router_totals', where: 'at < ?', whereArgs: [cut]);
  }
}
