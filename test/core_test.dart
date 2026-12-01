import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_monitor/core/format.dart';
import 'package:wifi_monitor/core/signal.dart';
import 'package:wifi_monitor/data/models/models.dart';
import 'package:wifi_monitor/services/oui_lookup.dart';
import 'package:wifi_monitor/state/usage_controller.dart';
import 'package:wifi_monitor/ui/screens/network_info_screen.dart';

void main() {
  group('SignalMath', () {
    test('quality percent is clamped linear scale', () {
      expect(SignalMath.qualityPercent(-40), 100);
      expect(SignalMath.qualityPercent(-50), 100);
      expect(SignalMath.qualityPercent(-75), 50);
      expect(SignalMath.qualityPercent(-100), 0);
      expect(SignalMath.qualityPercent(-120), 0);
    });

    test('levels map to Excellent/Good/Fair/Weak', () {
      expect(SignalMath.level(-50), SignalLevel.excellent);
      expect(SignalMath.level(-55), SignalLevel.excellent);
      expect(SignalMath.level(-60), SignalLevel.good);
      expect(SignalMath.level(-70), SignalLevel.fair);
      expect(SignalMath.level(-80), SignalLevel.weak);
      expect(SignalMath.bars(-80), 1);
      expect(SignalMath.bars(-50), 4);
    });

    test('band and channel from frequency', () {
      expect(SignalMath.band(2437), '2.4 GHz');
      expect(SignalMath.channel(2437), 6);
      expect(SignalMath.channel(2484), 14);
      expect(SignalMath.band(5180), '5 GHz');
      expect(SignalMath.channel(5180), 36);
      expect(SignalMath.band(5955), '6 GHz');
      expect(SignalMath.channel(5955), 1);
      expect(SignalMath.band(null), isNull);
      expect(SignalMath.band(-1), isNull);
    });
  });

  group('Fmt', () {
    test('bytes use decimal units', () {
      expect(Fmt.bytes(0), '0 B');
      expect(Fmt.bytes(999), '999 B');
      expect(Fmt.bytes(1500), '1.5 KB');
      expect(Fmt.bytes(2500000000), '2.5 GB');
      expect(Fmt.bytes(null), '—');
    });

    test('bitrate', () {
      expect(Fmt.bitrate(12500000), '12.5 Mbps');
      expect(Fmt.bitrate(950000000), '950 Mbps');
      expect(Fmt.bitrate(1200000000), '1.20 Gbps');
      expect(Fmt.bitrate(800), '800 bps');
    });
  });

  group('NetworkSnapshot', () {
    test('parses native map and hides missing values', () {
      final s = NetworkSnapshot.fromMap({
        'connected': true,
        'transport': 'wifi',
        'onWifi': true,
        'locationEnabled': true,
        'internetValidated': true,
        'internetCapable': true,
        'ssid': 'HomeNet',
        'rssi': -61,
        'frequency': 5200,
        'ipv4': '192.168.1.20',
        'prefixLength': 24,
        'gateway': '192.168.1.1',
        'dnsServers': ['192.168.1.1', '1.1.1.1'],
      });
      expect(s.connectionTypeLabel, 'Wi-Fi');
      expect(s.band, '5 GHz');
      expect(s.channel, 40);
      expect(s.signalLevel, SignalLevel.good);
      expect(s.dnsServers.length, 2);
      expect(s.ssidHidden, isFalse);
      expect(s.networkKey, 'ssid:HomeNet');
    });

    test('ssid hidden when on wifi without name', () {
      final s = NetworkSnapshot.fromMap({'connected': true, 'transport': 'wifi', 'onWifi': true, 'gateway': '10.0.0.1'});
      expect(s.ssidHidden, isTrue);
      expect(s.networkKey, 'gw:10.0.0.1');
    });

    test('disconnected snapshot', () {
      final s = NetworkSnapshot.disconnected();
      expect(s.connected, isFalse);
      expect(s.connectionTypeLabel, 'Not connected');
    });
  });

  group('OUI lookup', () {
    final o = OuiLookup.fromTable({'001A11': 'Google', 'F0D5BF': 'Intel'});
    test('normalises formats', () {
      expect(OuiLookup.normalize('00:1a:11:22:33:44'), '001A11223344');
      expect(OuiLookup.normalize('00-1A-11-22-33-44'), '001A11223344');
      expect(OuiLookup.normalize('bad'), isNull);
    });
    test('vendor for global MAC, none for randomised MAC', () {
      expect(o.vendorFor('00:1a:11:00:00:01'), 'Google');
      expect(OuiLookup.isLocallyAdministered('02:1a:11:00:00:01'), isTrue);
      expect(OuiLookup.isLocallyAdministered('da:a1:19:00:00:01'), isTrue);
      expect(o.vendorFor('02:1a:11:00:00:01'), isNull);
      expect(o.vendorFor(null), isNull);
    });
    test('parse table', () {
      final m = OuiLookup.parse('001A11\tGoogle\nF0D5BF\tIntel Corporate\nbadline');
      expect(m.length, 2);
      expect(m['F0D5BF'], 'Intel Corporate');
    });
  });

  group('UsageMath', () {
    final now = DateTime(2026, 12, 1, 15, 30);
    test('range bounds', () {
      final (s, e) = UsageMath.rangeBounds(UsageRange.today, now: now);
      expect(s, DateTime(2026, 12, 1));
      expect(e, now);
      final (ys, ye) = UsageMath.rangeBounds(UsageRange.yesterday, now: now);
      expect(ys, DateTime(2026, 11, 30));
      expect(ye, DateTime(2026, 12, 1));
      final (ws, _) = UsageMath.rangeBounds(UsageRange.last7, now: now);
      expect(ws, DateTime(2026, 11, 25));
      final (ms, _) = UsageMath.rangeBounds(UsageRange.last30, now: now);
      expect(ms, DateTime(2026, 11, 2));
      final (cs, ce) = UsageMath.rangeBounds(UsageRange.custom,
          now: now, customStart: DateTime(2026, 11, 10, 9), customEnd: DateTime(2026, 11, 12, 18));
      expect(cs, DateTime(2026, 11, 10));
      expect(ce, DateTime(2026, 11, 13));
    });

    test('daily and hourly buckets', () {
      final d = UsageMath.buckets(DateTime(2026, 11, 25), now, hourly: false);
      expect(d.length, 7);
      expect(d.last.$2, now);
      final h = UsageMath.buckets(DateTime(2026, 12, 1), now, hourly: true);
      expect(h.length, 16);
    });

    test('aggregates samples into buckets by network type', () {
      final buckets = UsageMath.buckets(DateTime(2026, 11, 30), DateTime(2026, 12, 2), hourly: false);
      final samples = [
        UsageSample(start: DateTime(2026, 11, 30, 10), end: DateTime(2026, 11, 30, 10, 1), rxBytes: 100, txBytes: 10, networkType: 'Wi-Fi', ssid: 'Home'),
        UsageSample(start: DateTime(2026, 11, 30, 11), end: DateTime(2026, 11, 30, 11, 1), rxBytes: 50, txBytes: 5, networkType: 'Mobile data'),
        UsageSample(start: DateTime(2026, 12, 1, 9), end: DateTime(2026, 12, 1, 9, 1), rxBytes: 7, txBytes: 3, networkType: 'Wi-Fi'),
      ];
      final r = UsageMath.fromSamples(samples, buckets);
      expect(r[0].wifiRx, 100);
      expect(r[0].mobileRx, 50);
      expect(r[0].total, 165);
      expect(r[1].total, 10);
    });

    test('weekly grouping starts on Monday', () {
      final daily = [
        for (var i = 0; i < 14; i++)
          UsageBucket(
            start: DateTime(2026, 11, 16).add(Duration(days: i)),
            end: DateTime(2026, 11, 17).add(Duration(days: i)),
            wifiRx: 10,
            wifiTx: 1,
          ),
      ];
      final w = UsageMath.weekly(daily);
      expect(w.length, 2);
      expect(w.first.start, DateTime(2026, 11, 16)); // a Monday
      expect(w.first.wifiRx, 70);
    });
  });

  group('Security advice', () {
    NetworkSnapshot wifi(String? sec) => NetworkSnapshot.fromMap({
          'connected': true,
          'transport': 'wifi',
          'onWifi': true,
          'securityType': sec,
          'gateway': '192.168.1.1',
        });
    test('warns on open and WEP networks', () {
      expect(SecurityAdvice.forSnapshot(wifi('Open (no password)')).first.warning, isTrue);
      expect(SecurityAdvice.forSnapshot(wifi('WEP')).first.warning, isTrue);
      expect(SecurityAdvice.forSnapshot(wifi('WPA3-Personal (SAE)')).first.warning, isFalse);
    });
    test('unknown security is not reported as safe', () {
      expect(SecurityAdvice.forSnapshot(wifi(null)).first.title, 'Security type unknown');
    });
  });
}
