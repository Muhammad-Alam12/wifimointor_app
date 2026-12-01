import 'package:material_ui/material_ui.dart';

import '../widgets/common.dart';

class _Section {
  final String title;
  final String body;
  const _Section(this.title, this.body);
}

const _privacy = [
  _Section('Summary',
      'WiFi Monitor has no accounts, no ads, no analytics and no tracking. Everything it stores stays on your phone. '
      'It never reads, intercepts or redirects the traffic of your phone\'s apps or of other devices.'),
  _Section('Data stored on your phone',
      '• Speed test results (speeds, ping, time, network name, test server).\n'
      '• Devices found on your local network (IP address, name, manufacturer, MAC address when Android or your '
      'router provides it, first/last seen times) and when they appeared or disappeared.\n'
      '• Data usage totals of this phone, with the connection type and Wi-Fi name, recorded while the app is open.\n'
      '• Router traffic counters, if you connect a router.\n'
      'This data is excluded from Android cloud backups. Delete it any time in More › Delete all app data, '
      'or by uninstalling the app.'),
  _Section('Data sent off your phone',
      '• Speed test: the app downloads and uploads test data to Cloudflare\'s speed test service '
      '(speed.cloudflare.com). Like any website, Cloudflare receives your IP address; the uploaded data is random '
      'bytes. See Cloudflare\'s privacy policy at cloudflare.com/privacypolicy.\n'
      '• Router: if you connect an OpenWrt router, your router address, username and password are sent only to '
      'that router on your local network. The password is held in memory and never stored.\n'
      'Nothing else leaves your phone. The app has no servers of its own.'),
  _Section('Permissions',
      '• Location: Android only reveals the Wi-Fi network name (SSID) and access point ID (BSSID) to apps with '
      'location permission. WiFi Monitor uses it only for that and never reads your GPS location.\n'
      '• Wi-Fi and network state: to show signal, frequency, IP, gateway and DNS information.\n'
      '• Wi-Fi multicast: to receive UPnP replies from devices during a scan you start.\n'
      '• Internet: for the speed test, router API and local device discovery.\n'
      '• Usage access (optional, granted by you in Settings): to show this phone\'s data usage history from Android. '
      'The app reads device-wide totals only, not per-app or per-site data.'),
  _Section('Local network scanning',
      'Device discovery runs only when you tap Scan, only on the Wi-Fi network you are connected to, and only after '
      'you confirm you are allowed to scan it. It checks which local addresses respond and listens for devices that '
      'announce themselves. It does not capture traffic.'),
  _Section('Children',
      'The app is a general network utility and is not directed at children.'),
  _Section('Changes and contact',
      'Changes to this policy will be published with app updates. For questions, contact the developer at the '
      'email address shown on the app\'s Google Play listing.'),
];

const _about = [
  _Section('Works on any Android phone (8.0+)',
      '• Dashboard: connection status, type, IP, gateway, internet check, live throughput of this phone.\n'
      '• Wi-Fi details and live signal monitor (dBm, quality, band, frequency, link speed).\n'
      '• Speed test with download, upload, ping and jitter, plus history.\n'
      '• Network & DNS information with basic security tips.\n'
      '• This phone\'s data usage history (complete with Usage access; otherwise only while the app is open).'),
  _Section('Works, with Android limits',
      '• Wi-Fi name needs location permission and location services on.\n'
      '• Security type needs Android 12+.\n'
      '• Device discovery finds devices that answer probes or UPnP. It cannot guarantee a complete list. On Android '
      '10+ other devices\' MAC addresses (and so manufacturers) are usually hidden.'),
  _Section('Needs a supported router',
      '• OpenWrt (LuCI/rpcd): complete client list, connection history, total usage; per-device download/upload '
      'needs the nlbwmon package.\n'
      '• UPnP IGD routers: router name/model and total internet usage only.\n'
      '• Other routers have no public API for apps, so per-device usage is not available.'),
  _Section('Not included, on purpose',
      'No VPN service, packet capture, or traffic interception. Measuring other devices\' traffic from a phone '
      'would require intercepting it, which this app does not do.'),
];

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) => _DocScreen(title: 'Privacy policy', sections: _privacy, footer: 'Effective December 2026');
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) => _DocScreen(title: 'About & limitations', sections: _about, footer: 'WiFi Monitor 1.0.0');
}

class _DocScreen extends StatelessWidget {
  const _DocScreen({required this.title, required this.sections, this.footer});
  final String title;
  final List<_Section> sections;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: PageBody(children: [
        for (final s in sections)
          SectionCard(
            title: s.title,
            child: Text(s.body, style: t.textTheme.bodyMedium?.copyWith(height: 1.5)),
          ),
        if (footer != null) Center(child: Text(footer!, style: t.textTheme.bodySmall)),
      ]),
    );
  }
}
