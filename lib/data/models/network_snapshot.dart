import '../../core/signal.dart';

/// The state of the phone's active network, as reported by Android.
/// Every field is nullable because Android only reveals some values under
/// specific conditions (permission granted, location on, connected to Wi-Fi).
class NetworkSnapshot {
  final bool connected;
  final String transport; // wifi, cellular, ethernet, vpn, bluetooth, other, none
  final bool onWifi;
  final bool? wifiEnabled;
  final bool locationEnabled;
  final bool internetValidated;
  final bool internetCapable;
  final bool? metered;
  final String? ssid;
  final String? bssid;
  final int? rssi;
  final int? frequency;
  final int? linkSpeedMbps;
  final int? txLinkSpeedMbps;
  final int? rxLinkSpeedMbps;
  final int? maxTxLinkSpeedMbps;
  final String? wifiStandard;
  final String? securityType;
  final String? ipv4;
  final int? prefixLength;
  final List<String> ipv6;
  final String? gateway;
  final List<String> dnsServers;
  final bool? privateDnsActive;
  final String? privateDnsServer;
  final String? interfaceName;
  final int? estDownKbps;
  final int? estUpKbps;
  final int sdkInt;
  final DateTime takenAt;

  const NetworkSnapshot({
    required this.connected,
    required this.transport,
    required this.onWifi,
    required this.locationEnabled,
    required this.internetValidated,
    required this.internetCapable,
    required this.takenAt,
    this.wifiEnabled,
    this.metered,
    this.ssid,
    this.bssid,
    this.rssi,
    this.frequency,
    this.linkSpeedMbps,
    this.txLinkSpeedMbps,
    this.rxLinkSpeedMbps,
    this.maxTxLinkSpeedMbps,
    this.wifiStandard,
    this.securityType,
    this.ipv4,
    this.prefixLength,
    this.ipv6 = const [],
    this.gateway,
    this.dnsServers = const [],
    this.privateDnsActive,
    this.privateDnsServer,
    this.interfaceName,
    this.estDownKbps,
    this.estUpKbps,
    this.sdkInt = 0,
  });

  factory NetworkSnapshot.disconnected() => NetworkSnapshot(
        connected: false,
        transport: 'none',
        onWifi: false,
        locationEnabled: false,
        internetValidated: false,
        internetCapable: false,
        takenAt: DateTime.now(),
      );

  factory NetworkSnapshot.fromMap(Map<dynamic, dynamic> m) {
    int? i(String k) => (m[k] as num?)?.toInt();
    List<String> l(String k) => ((m[k] as List?) ?? const []).map((e) => e.toString()).toList();
    return NetworkSnapshot(
      connected: m['connected'] == true,
      transport: (m['transport'] as String?) ?? 'none',
      onWifi: m['onWifi'] == true,
      wifiEnabled: m['wifiEnabled'] as bool?,
      locationEnabled: m['locationEnabled'] == true,
      internetValidated: m['internetValidated'] == true,
      internetCapable: m['internetCapable'] == true,
      metered: m['metered'] as bool?,
      ssid: m['ssid'] as String?,
      bssid: m['bssid'] as String?,
      rssi: i('rssi'),
      frequency: i('frequency'),
      linkSpeedMbps: i('linkSpeedMbps'),
      txLinkSpeedMbps: i('txLinkSpeedMbps'),
      rxLinkSpeedMbps: i('rxLinkSpeedMbps'),
      maxTxLinkSpeedMbps: i('maxTxLinkSpeedMbps'),
      wifiStandard: m['wifiStandard'] as String?,
      securityType: m['securityType'] as String?,
      ipv4: m['ipv4'] as String?,
      prefixLength: i('prefixLength'),
      ipv6: l('ipv6'),
      gateway: m['gateway'] as String?,
      dnsServers: l('dnsServers'),
      privateDnsActive: m['privateDnsActive'] as bool?,
      privateDnsServer: m['privateDnsServer'] as String?,
      interfaceName: m['interfaceName'] as String?,
      estDownKbps: i('estDownKbps'),
      estUpKbps: i('estUpKbps'),
      sdkInt: i('sdkInt') ?? 0,
      takenAt: DateTime.now(),
    );
  }

  String get connectionTypeLabel => switch (transport) {
        'wifi' => 'Wi-Fi',
        'cellular' => 'Mobile data',
        'ethernet' => 'Ethernet',
        'vpn' => onWifi ? 'VPN over Wi-Fi' : 'VPN',
        'bluetooth' => 'Bluetooth tether',
        'none' => 'Not connected',
        _ => 'Other',
      };

  String? get band => SignalMath.band(frequency);
  int? get channel => SignalMath.channel(frequency);
  SignalLevel? get signalLevel => rssi == null ? null : SignalMath.level(rssi!);
  int? get signalPercent => rssi == null ? null : SignalMath.qualityPercent(rssi!);

  /// True when we are on Wi-Fi but Android withheld the network name,
  /// which happens without location permission or with location services off.
  bool get ssidHidden => onWifi && ssid == null;

  /// Network key used to group discovered devices per Wi-Fi network.
  String get networkKey {
    // SSID rather than BSSID so mesh / multi-AP homes count as one network.
    if (ssid != null) return 'ssid:$ssid';
    if (gateway != null) return 'gw:$gateway';
    return 'unknown';
  }
}
