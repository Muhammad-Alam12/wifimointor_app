import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/signal.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../../services/native_bridge.dart';
import '../../services/permission_service.dart';
import '../../state/network_controller.dart';
import '../widgets/common.dart';
import 'network_info_screen.dart';
import 'signal_screen.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.onNavigate});
  final void Function(int tab) onNavigate;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<NetworkController>();
    final s = c.snapshot;
    return Scaffold(
      appBar: AppBar(
        title: const Text('WiFi Monitor'),
        actions: [
          IconButton(
            tooltip: 'Refresh network information',
            onPressed: c.loading ? null : c.refresh,
            icon: c.loading
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: s == null
          ? (c.error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: ErrorBanner(c.error!, onRetry: c.refresh)))
              : const Center(child: CircularProgressIndicator()))
          : PageBody(
              onRefresh: c.refresh,
              children: [
                if (c.error != null) ErrorBanner(c.error!, onRetry: c.refresh),
                _HeroCard(snapshot: s),
                if (s.ssidHidden) _SsidHiddenNote(snapshot: s, access: c.locationAccess),
                _LiveThroughputCard(throughput: c.throughput, supported: c.trafficSupported, connected: s.connected),
                if (s.onWifi) _WifiDetailsCard(snapshot: s),
                _AddressCard(snapshot: s),
                _QuickActions(onNavigate: onNavigate),
              ],
            ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.snapshot});
  final NetworkSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final t = Theme.of(context);
    final level = s.signalLevel;
    final IconData icon;
    final String title;
    final String subtitle;
    if (!s.connected) {
      icon = Icons.wifi_off_rounded;
      title = 'Not connected';
      subtitle = s.wifiEnabled == false ? 'Wi-Fi is turned off' : 'No active network';
    } else if (s.onWifi) {
      icon = Icons.wifi_rounded;
      title = s.ssid ?? 'Wi-Fi (name hidden)';
      subtitle = s.connectionTypeLabel;
    } else {
      icon = s.transport == 'cellular' ? Icons.signal_cellular_alt_rounded : Icons.lan_rounded;
      title = s.connectionTypeLabel;
      subtitle = s.wifiEnabled == true ? 'Wi-Fi is on but not connected' : 'Wi-Fi is off';
    }
    final internetOk = s.internetValidated;
    return Container(
      decoration: BoxDecoration(
        gradient: s.connected
            ? AppColors.brandGradient
            : const LinearGradient(colors: [Color(0xFF475569), Color(0xFF334155)]),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(color: AppColors.brand.withValues(alpha: 0.25), blurRadius: 24, offset: const Offset(0, 10)),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(16)),
            child: Icon(icon, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: t.textTheme.titleLarge?.copyWith(color: Colors.white),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              Text(subtitle, style: t.textTheme.bodyMedium?.copyWith(color: Colors.white70)),
            ]),
          ),
          if (s.onWifi && s.rssi != null)
            Column(children: [
              Text('${s.rssi} dBm',
                  style: t.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
              Text(SignalMath.levelLabel(level!), style: t.textTheme.labelMedium?.copyWith(color: Colors.white70)),
            ]),
        ]),
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _chip(
            internetOk ? Icons.public_rounded : Icons.public_off_rounded,
            !s.connected ? 'Offline' : (internetOk ? 'Internet OK' : 'No internet access'),
          ),
          if (s.onWifi && s.band != null) _chip(Icons.graphic_eq_rounded, s.band!),
          if (s.onWifi && s.signalPercent != null) _chip(Icons.network_wifi_rounded, '${s.signalPercent}% signal'),
          if (s.metered == true) _chip(Icons.data_usage_rounded, 'Metered'),
        ]),
      ]),
    );
  }

  Widget _chip(IconData i, String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(100)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, size: 14, color: Colors.white),
          const SizedBox(width: 6),
          Text(s, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
        ]),
      );
}

class _SsidHiddenNote extends StatelessWidget {
  const _SsidHiddenNote({required this.snapshot, required this.access});
  final NetworkSnapshot snapshot;
  final LocationAccess? access;

  @override
  Widget build(BuildContext context) {
    final c = context.read<NetworkController>();
    final platform = context.read<NetworkPlatform>();
    String text;
    Widget? action;
    if (access != LocationAccess.granted) {
      text = 'Android hides the Wi-Fi name unless the app has location permission. '
          'It is used only to show your network name.';
      action = TextButton(
        onPressed: () async {
          final r = await c.requestLocation();
          if (r == LocationAccess.permanentlyDenied) await platform.openAppSettings();
        },
        child: Text(access == LocationAccess.permanentlyDenied ? 'Open settings' : 'Allow'),
      );
    } else if (!snapshot.locationEnabled) {
      text = 'Turn on Location in quick settings so Android can show the Wi-Fi name.';
      action = TextButton(onPressed: platform.openLocationSettings, child: const Text('Location settings'));
    } else {
      text = 'Android did not report the Wi-Fi name for this network.';
    }
    return LimitationNote(text, icon: Icons.visibility_off_outlined, action: action);
  }
}

class _LiveThroughputCard extends StatelessWidget {
  const _LiveThroughputCard({required this.throughput, required this.supported, required this.connected});
  final Throughput? throughput;
  final bool supported;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final th = throughput;
    return SectionCard(
      title: 'Current activity on this phone',
      icon: Icons.swap_vert_rounded,
      child: Column(children: [
        Row(children: [
          Expanded(
            child: MetricTile(
              label: 'Download',
              value: th == null ? '—' : Fmt.bitrate(th.downBps),
              icon: Icons.arrow_downward_rounded,
              color: AppColors.download,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: MetricTile(
              label: 'Upload',
              value: th == null ? '—' : Fmt.bitrate(th.upBps),
              icon: Icons.arrow_upward_rounded,
              color: AppColors.upload,
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Text(
          !supported
              ? 'This device does not report traffic counters.'
              : 'Live traffic of all apps on this phone (Android TrafficStats), updated every 2 s. '
                  'This is current usage, not your connection\'s maximum speed — run a speed test for that.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ]),
    );
  }
}

class _WifiDetailsCard extends StatelessWidget {
  const _WifiDetailsCard({required this.snapshot});
  final NetworkSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final t = Theme.of(context);
    return SectionCard(
      title: 'Wi-Fi link',
      icon: Icons.wifi_rounded,
      trailing: TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SignalScreen())),
        child: const Text('Live signal'),
      ),
      child: Column(children: [
        if (s.rssi != null) ...[
          Row(children: [
            SignalBars(rssi: s.rssi, size: 28),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${SignalMath.levelLabel(s.signalLevel!)} signal', style: t.textTheme.titleMedium),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: s.signalPercent! / 100),
                    duration: const Duration(milliseconds: 500),
                    builder: (_, v, _) => LinearProgressIndicator(
                      value: v,
                      minHeight: 8,
                      color: AppColors.forSignal(s.signalLevel!),
                      backgroundColor: t.dividerColor,
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 14),
            Text('${s.signalPercent}%', style: t.textTheme.titleMedium),
          ]),
          const SizedBox(height: 8),
        ],
        InfoRow('Signal strength', s.rssi == null ? null : '${s.rssi} dBm', icon: Icons.network_wifi_rounded),
        InfoRow('Band', s.band, icon: Icons.graphic_eq_rounded),
        InfoRow('Frequency',
            s.frequency == null ? null : '${s.frequency} MHz${s.channel != null ? ' · ch ${s.channel}' : ''}',
            icon: Icons.waves_rounded),
        InfoRow('Link speed', s.linkSpeedMbps == null ? null : '${s.linkSpeedMbps} Mbps',
            icon: Icons.speed_rounded, hint: 'Radio rate to the router, not internet speed'),
        if (s.wifiStandard != null) InfoRow('Standard', s.wifiStandard, icon: Icons.router_outlined),
      ]),
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.snapshot});
  final NetworkSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return SectionCard(
      title: 'Connection',
      icon: Icons.lan_outlined,
      trailing: TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NetworkInfoScreen())),
        child: const Text('Details'),
      ),
      child: Column(children: [
        InfoRow('Connection type', s.connectionTypeLabel, icon: Icons.settings_ethernet_rounded),
        InfoRow('Internet', !s.connected ? 'Offline' : (s.internetValidated ? 'Reachable' : 'Not verified by Android'),
            icon: Icons.public_rounded,
            valueColor: s.internetValidated ? AppColors.download : AppColors.ping),
        InfoRow('Local IP', s.ipv4, icon: Icons.smartphone_rounded),
        InfoRow('Gateway / router', s.gateway, icon: Icons.router_rounded),
      ]),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.onNavigate});
  final void Function(int) onNavigate;

  @override
  Widget build(BuildContext context) {
    Widget action(IconData i, String label, Color color, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              Icon(i, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
              Icon(Icons.chevron_right_rounded, color: color),
            ]),
          ),
        );
    return ResponsiveGrid(minTileWidth: 160, children: [
      action(Icons.speed_rounded, 'Speed test', AppColors.brand, () => onNavigate(1)),
      action(Icons.radar_rounded, 'Scan devices', AppColors.teal, () => onNavigate(2)),
      action(Icons.insert_chart_outlined_rounded, 'Usage', AppColors.upload, () => onNavigate(3)),
      action(Icons.show_chart_rounded, 'Live signal', AppColors.ping,
          () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SignalScreen()))),
    ]);
  }
}
