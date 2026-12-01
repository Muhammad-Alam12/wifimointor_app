import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../../state/network_controller.dart';
import '../widgets/common.dart';

/// Rule-based tips from what Android reports. Not a security audit.
class SecurityAdvice {
  final String title;
  final String body;
  final bool warning;
  const SecurityAdvice(this.title, this.body, {this.warning = false});

  static List<SecurityAdvice> forSnapshot(NetworkSnapshot s) {
    final out = <SecurityAdvice>[];
    final sec = s.securityType;
    if (s.onWifi) {
      if (sec == null) {
        out.add(const SecurityAdvice('Security type unknown',
            'Android 12 or newer is needed to report the Wi-Fi security type. Check it in your router settings.'));
      } else if (sec.startsWith('Open')) {
        out.add(const SecurityAdvice('Open network',
            'Anyone nearby can join and may see unencrypted traffic. Avoid logging in to sensitive accounts, '
                'or use a trusted VPN. If this is your network, enable WPA2 or WPA3 on the router.',
            warning: true));
      } else if (sec == 'WEP') {
        out.add(const SecurityAdvice('WEP is broken',
            'WEP encryption can be cracked in minutes. Switch your router to WPA2-Personal (AES) or WPA3.',
            warning: true));
      } else if (sec.startsWith('WPA/WPA2')) {
        out.add(const SecurityAdvice('WPA2 in use',
            'WPA2 with a long, unique password is reasonable. If your router and devices support it, WPA3 is stronger.'));
      } else if (sec.contains('WPA3') || sec.contains('OWE')) {
        out.add(SecurityAdvice('$sec in use', 'This is the current strongest Wi-Fi security standard.'));
      }
    }
    if (s.privateDnsActive == true) {
      out.add(const SecurityAdvice('Private DNS is on', 'Your DNS lookups are encrypted.'));
    } else if (s.connected) {
      out.add(const SecurityAdvice('Consider Private DNS',
          'Android can encrypt DNS lookups (Settings › Network › Private DNS) so others on the network cannot see '
              'which sites you look up.'));
    }
    if (s.onWifi && s.gateway != null) {
      out.add(const SecurityAdvice('Router basics',
          'Change the router\'s default admin password, keep its firmware updated, disable WPS, and turn off '
              'remote administration if you do not use it.'));
    }
    return out;
  }
}

class NetworkInfoScreen extends StatelessWidget {
  const NetworkInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<NetworkController>();
    final s = c.snapshot;
    return Scaffold(
      appBar: AppBar(title: const Text('Network & security'), actions: [
        IconButton(onPressed: c.loading ? null : c.refresh, icon: const Icon(Icons.refresh_rounded)),
      ]),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : PageBody(onRefresh: c.refresh, children: [
              SectionCard(
                title: 'Status',
                icon: Icons.info_outline_rounded,
                child: Column(children: [
                  InfoRow('Connection', s.connected ? 'Connected' : 'Disconnected',
                      valueColor: s.connected ? AppColors.download : AppColors.danger),
                  InfoRow('Type', s.connectionTypeLabel),
                  InfoRow('Internet', s.internetValidated ? 'Validated by Android' : 'Not validated'),
                  InfoRow('Metered', s.metered == null ? null : (s.metered! ? 'Yes' : 'No')),
                  if (s.interfaceName != null) InfoRow('Interface', s.interfaceName),
                ]),
              ),
              if (s.onWifi)
                SectionCard(
                  title: 'Wi-Fi',
                  icon: Icons.wifi_rounded,
                  child: Column(children: [
                    InfoRow('Network name (SSID)', s.ssid),
                    InfoRow('Access point (BSSID)', s.bssid),
                    InfoRow('Security', s.securityType, hint: s.securityType == null ? 'Requires Android 12+' : null),
                    InfoRow('Frequency', s.frequency == null ? null : '${s.frequency} MHz (${s.band ?? '?'})'),
                    InfoRow('Channel', s.channel?.toString()),
                    InfoRow('Standard', s.wifiStandard),
                  ]),
                ),
              SectionCard(
                title: 'Addresses',
                icon: Icons.lan_rounded,
                child: Column(children: [
                  InfoRow('Local IPv4', s.ipv4 == null ? null : '${s.ipv4}${s.prefixLength != null ? '/${s.prefixLength}' : ''}'),
                  InfoRow('Gateway / router', s.gateway),
                  for (final v6 in s.ipv6) InfoRow('IPv6', v6),
                ]),
              ),
              SectionCard(
                title: 'DNS',
                icon: Icons.dns_rounded,
                child: Column(children: [
                  if (s.dnsServers.isEmpty) const InfoRow('DNS servers', null),
                  for (var i = 0; i < s.dnsServers.length; i++) InfoRow('DNS server ${i + 1}', s.dnsServers[i]),
                  InfoRow('Private DNS', s.privateDnsActive == null ? null : (s.privateDnsActive! ? 'Active' : 'Off')),
                  if (s.privateDnsServer != null) InfoRow('Private DNS host', s.privateDnsServer),
                ]),
              ),
              SectionCard(
                title: 'Security recommendations',
                icon: Icons.shield_outlined,
                child: Column(children: [
                  for (final a in SecurityAdvice.forSnapshot(s))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        a.warning ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
                        color: a.warning ? AppColors.danger : AppColors.teal,
                      ),
                      title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(a.body),
                    ),
                  const SizedBox(height: 4),
                  const LimitationNote(
                    'These tips are based only on what Android reports about your connection. The app cannot log in '
                    'to or inspect your router\'s configuration, so it cannot audit or guarantee your network\'s security.',
                  ),
                ]),
              ),
            ]),
    );
  }
}
