import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wifi_monitor/data/db/app_database.dart';
import 'package:wifi_monitor/data/models/models.dart';
import 'package:wifi_monitor/data/repositories/repositories.dart';
import 'package:wifi_monitor/state/usage_controller.dart';

import 'fakes.dart';

void main() {
  sqfliteFfiInit();
  late AppDatabase db;

  setUp(() async {
    db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
  });
  tearDown(() => db.close());

  NetworkDevice dev(String ip, {String? mac, String? host}) => NetworkDevice(
        networkKey: 'ssid:Home',
        ip: ip,
        mac: mac,
        hostname: host,
        firstSeen: DateTime.now(),
        lastSeen: DateTime.now(),
        sources: {DiscoverySource.tcpProbe},
        online: true,
      );

  group('DeviceRepository', () {
    test('first scan stores devices without flagging them new', () async {
      final r = DeviceRepository(db);
      final list = await r.mergeScan('ssid:Home', [dev('192.168.1.2'), dev('192.168.1.3')], source: 'scan');
      expect(list.length, 2);
      expect(list.every((d) => d.online && !d.isNew), isTrue);
      final ev = await r.events(networkKey: 'ssid:Home');
      expect(ev.where((e) => e.kind == 'joined').length, 2);
    });

    test('later scans flag new devices and log devices that left', () async {
      final r = DeviceRepository(db);
      await r.mergeScan('ssid:Home', [dev('192.168.1.2'), dev('192.168.1.3')], source: 'scan');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final list = await r.mergeScan('ssid:Home', [dev('192.168.1.2'), dev('192.168.1.9', host: 'tv')], source: 'scan');
      expect(list.length, 3);
      expect(list.firstWhere((d) => d.ip == '192.168.1.9').isNew, isTrue);
      expect(list.firstWhere((d) => d.ip == '192.168.1.3').online, isFalse);
      final ev = await r.events(networkKey: 'ssid:Home');
      expect(ev.any((e) => e.kind == 'new' && e.label == 'tv'), isTrue);
      expect(ev.any((e) => e.kind == 'left'), isTrue);
    });

    test('history survives an app restart (re-opened repository)', () async {
      await DeviceRepository(db).mergeScan('ssid:Home', [dev('192.168.1.2')], source: 'scan');
      final again = DeviceRepository(db);
      final stored = await again.devicesFor('ssid:Home');
      expect(stored.single.ip, '192.168.1.2');
      // No spurious "joined" event on the next scan after restart.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await again.mergeScan('ssid:Home', [dev('192.168.1.2')], source: 'scan');
      final ev = await again.events(networkKey: 'ssid:Home');
      expect(ev.where((e) => e.kind == 'joined').length, 1);
    });

    test('device gaining a MAC keeps one record; rename and clear', () async {
      final r = DeviceRepository(db);
      await r.mergeScan('ssid:Home', [dev('192.168.1.5')], source: 'scan');
      final list = await r.mergeScan('ssid:Home', [dev('192.168.1.5', mac: 'AA:BB:CC:00:11:22')], source: 'scan');
      expect(list.length, 1);
      expect((await r.devicesFor('ssid:Home')).length, 1);
      await r.rename(list.single, 'Printer');
      expect((await r.devicesFor('ssid:Home')).single.displayName, 'Printer');
      await r.clear();
      expect(await r.devicesFor('ssid:Home'), isEmpty);
      expect(await r.events(), isEmpty);
    });
  });

  group('Usage', () {
    test('samples are saved, filtered by date and cleared', () async {
      final r = UsageRepository(db);
      await r.add(UsageSample(start: DateTime(2026, 11, 30, 10), end: DateTime(2026, 11, 30, 10, 1), rxBytes: 10, txBytes: 1, networkType: 'Wi-Fi', ssid: 'Home'));
      await r.add(UsageSample(start: DateTime(2026, 12, 1, 10), end: DateTime(2026, 12, 1, 10, 1), rxBytes: 20, txBytes: 2, networkType: 'Mobile data'));
      expect((await r.samples(DateTime(2026, 12, 1), DateTime(2026, 12, 2))).single.rxBytes, 20);
      expect((await r.samples(DateTime(2026, 11, 1), DateTime(2026, 12, 2))).length, 2);
      await r.clear();
      expect(await r.samples(DateTime(2026, 11, 1), DateTime(2026, 12, 2)), isEmpty);
    });

    test('controller uses app samples without usage access and Android stats with it', () async {
      final repo = UsageRepository(db);
      final now = DateTime.now();
      await repo.add(UsageSample(start: now.subtract(const Duration(minutes: 5)), end: now, rxBytes: 1000, txBytes: 100, networkType: 'Wi-Fi', ssid: 'Home'));
      final p = FakePlatform();
      final c = UsageController(p, repo);
      await c.setRange(UsageRange.today);
      expect(c.source, UsageSource.app);
      expect(c.hourly, isTrue);
      expect(c.totalRx, 1000);

      p.usageAccess = true;
      p.usage = (b) => [
            for (var i = 0; i < b.length - 1; i++)
              UsageBucket(start: b[i], end: b[i + 1], wifiRx: 5000, wifiTx: 500, mobileRx: 100, mobileTx: 10),
          ];
      await c.setRange(UsageRange.last7);
      expect(c.source, UsageSource.android);
      expect(c.buckets.length, 7);
      expect(c.totalRx, 7 * 5100);
      expect(c.weeklyBuckets.fold<int>(0, (a, b) => a + b.rx), 7 * 5100);
    });
  });

  group('Router counters', () {
    test('per-device usage for today and yesterday from stored readings', () async {
      final r = RouterUsageRepository(db);
      final today = DateTime(2026, 12, 1);
      await r.saveReading('openwrt:x', today.subtract(const Duration(days: 1, hours: -1)), {'aa': (0, 0)}, (0, 0));
      await r.saveReading('openwrt:x', today, {'aa': (1800000000, 95000000)}, (2000000000, 100000000));
      await r.saveReading('openwrt:x', today.add(const Duration(hours: 20)), {'aa': (4300000000, 215000000)}, (5000000000, 300000000));
      final y = await r.deviceUsage('openwrt:x', 'AA', today.subtract(const Duration(days: 1)), today);
      final t = await r.deviceUsage('openwrt:x', 'aa', today, today.add(const Duration(days: 1)));
      expect(y.rx, 1800000000);
      expect(y.tx, 95000000);
      expect(t.rx, 2500000000);
      expect(t.tx, 120000000);
      expect(t.complete, isTrue);
      final tot = await r.totalUsage('openwrt:x', today, today.add(const Duration(days: 1)));
      expect(tot.rx, 3000000000);
      await r.clear();
      expect((await r.deviceUsage('openwrt:x', 'aa', today, today.add(const Duration(days: 1)))).total, 0);
    });
  });

  group('Speed tests', () {
    test('save, list newest first, delete, clear', () async {
      final r = SpeedTestRepository(db);
      for (var i = 0; i < 3; i++) {
        await r.save(SpeedTestResult(
          startedAt: DateTime(2026, 12, 1, 10 + i),
          duration: const Duration(seconds: 22),
          serverName: 'Cloudflare',
          connectionType: 'Wi-Fi',
          downloadMbps: 50.0 + i,
          uploadMbps: 10,
          pingMs: 12,
          jitterMs: 2,
        ));
      }
      final h = await r.history();
      expect(h.length, 3);
      expect(h.first.downloadMbps, 52);
      await r.delete(h.first.id!);
      expect((await r.history()).length, 2);
      await r.clear();
      expect(await r.history(), isEmpty);
    });
  });
}
