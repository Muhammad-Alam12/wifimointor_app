import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/repositories.dart';
import '../../services/report_service.dart';
import '../../state/network_controller.dart';
import '../../state/router_controller.dart';
import '../widgets/common.dart';
import '../widgets/device_tile.dart';
import 'device_detail_screen.dart';
import 'devices_screen.dart' show EventList;
import 'speed_test_screen.dart' show confirmDialog;

class RouterScreen extends StatefulWidget {
  const RouterScreen({super.key});

  @override
  State<RouterScreen> createState() => _RouterScreenState();
}

class _RouterScreenState extends State<RouterScreen> {
  late final RouterController _r;

  @override
  void initState() {
    super.initState();
    _r = context.read<RouterController>();
    _r.setVisible(true);
    if (_r.status == RouterStatus.connected) _r.refresh();
  }

  @override
  void dispose() {
    _r.setVisible(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = context.watch<RouterController>();
    final connected = r.status == RouterStatus.connected && r.reading != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Router monitoring'),
        actions: [
          if (connected) ...[
            IconButton(
              onPressed: r.refreshing ? null : r.refresh,
              icon: r.refreshing
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh_rounded),
            ),
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'report':
                    await ReportService.share('router_usage', ReportService.routerCsv(r));
                  case 'history':
                    if (!context.mounted) return;
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _RouterHistory()));
                  case 'clear':
                    if (await confirmDialog(context, 'Clear router usage history?', 'Stored router readings will be deleted.')) {
                      await r.clearHistory();
                    }
                  case 'disconnect':
                    await r.disconnect();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'history', child: Text('Connection history')),
                PopupMenuItem(value: 'report', child: Text('Export usage report')),
                PopupMenuItem(value: 'clear', child: Text('Clear usage history')),
                PopupMenuItem(value: 'disconnect', child: Text('Disconnect router')),
              ],
            ),
          ],
        ],
      ),
      body: switch (r.status) {
        RouterStatus.connecting => const Center(child: CircularProgressIndicator()),
        RouterStatus.connected when r.reading != null => _Connected(r: r),
        RouterStatus.connected => const Center(child: CircularProgressIndicator()),
        _ => _Setup(r: r),
      },
    );
  }
}

class _Setup extends StatefulWidget {
  const _Setup({required this.r});
  final RouterController r;

  @override
  State<_Setup> createState() => _SetupState();
}

class _SetupState extends State<_Setup> {
  late final _url = TextEditingController(
      text: widget.r.savedUrl ?? context.read<NetworkController>().snapshot?.gateway ?? '192.168.1.1');
  late final _user = TextEditingController(text: widget.r.savedUser ?? 'root');
  final _pass = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _url.dispose();
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.r;
    final t = Theme.of(context);
    return PageBody(children: [
      const LimitationNote(
        'Per-device usage can only come from your router. Scanning from a phone cannot measure other devices\' '
        'traffic, and this app never intercepts it. Connect a router you own using one of the supported methods.',
        icon: Icons.router_rounded,
      ),
      if (r.error != null) ErrorBanner(r.error!),
      SectionCard(
        title: 'OpenWrt router',
        icon: Icons.memory_rounded,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            'Full support: router model, connected devices, connection history, total usage, and per-device '
            'download/upload when the "nlbwmon" Bandwidth Monitor package is installed. Uses the official '
            'LuCI/ubus API with your router admin login.',
            style: t.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(labelText: 'Router address', hintText: '192.168.1.1', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _user,
            decoration: const InputDecoration(labelText: 'Username', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _pass,
            obscureText: _obscure,
            decoration: InputDecoration(
              labelText: 'Password',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('The password is kept in memory only and is never stored or sent anywhere except your router.',
              style: t.textTheme.bodySmall),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => r.connectOpenWrt(url: _url.text, username: _user.text, password: _pass.text),
            icon: const Icon(Icons.login_rounded),
            label: Text(r.status == RouterStatus.needsPassword ? 'Sign in again' : 'Connect'),
          ),
        ]),
      ),
      SectionCard(
        title: 'Any UPnP router',
        icon: Icons.settings_input_antenna_rounded,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            'Most home routers support UPnP. It provides the router name/model and total internet traffic only — '
            'no device list or per-device usage. No login needed; UPnP must be enabled on the router.',
            style: t.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: r.connectUpnp,
            icon: const Icon(Icons.search_rounded),
            label: const Text('Find my router'),
          ),
        ]),
      ),
      const LimitationNote(
        'Other routers (stock firmware from TP-Link, Netgear, ASUS, ISP routers, mesh systems) do not offer a '
        'public, documented API for apps. Use the router\'s own app or web page for per-device usage on those.',
      ),
    ]);
  }
}

class _Connected extends StatelessWidget {
  const _Connected({required this.r});
  final RouterController r;

  @override
  Widget build(BuildContext context) {
    final reading = r.reading!;
    final caps = reading.capabilities;
    final t = Theme.of(context);
    return PageBody(onRefresh: r.refresh, children: [
      if (r.error != null) ErrorBanner(r.error!, onRetry: r.refresh),
      SectionCard(
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(16)),
            child: const Icon(Icons.router_rounded, color: Colors.white, size: 30),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(reading.name ?? 'Router', style: t.textTheme.titleLarge, overflow: TextOverflow.ellipsis),
              if (reading.model != null && reading.model!.isNotEmpty) Text(reading.model!, style: t.textTheme.bodyMedium),
              if (reading.firmware != null) Text(reading.firmware!, style: t.textTheme.bodySmall),
              const SizedBox(height: 6),
              Row(children: [
                StatusPill(r.kind == 'openwrt' ? 'OpenWrt API' : 'UPnP IGD', color: AppColors.download, icon: Icons.link_rounded),
                const SizedBox(width: 8),
                Flexible(child: Text('Updated ${Fmt.relative(r.lastRefresh)}', style: t.textTheme.bodySmall)),
              ]),
            ]),
          ),
        ]),
      ),
      SectionCard(
        title: 'What this router provides',
        icon: Icons.checklist_rounded,
        child: Column(children: [
          _cap('Connected device list', caps.connectedDevices),
          _cap('Per-device download / upload', caps.perDeviceTraffic),
          _cap('Total internet usage', caps.totalTraffic),
          for (final n in reading.notes) Padding(padding: const EdgeInsets.only(top: 8), child: LimitationNote(n)),
        ]),
      ),
      if (caps.totalTraffic)
        SectionCard(
          title: 'Total network usage',
          icon: Icons.public_rounded,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _totals(context, 'Today', r.totalToday),
            const SizedBox(height: 10),
            _totals(context, 'Yesterday', r.totalYesterday),
            const SizedBox(height: 10),
            Text(
              'Daily totals are calculated from the router\'s counters each time the app reads them. Open the app '
              'regularly for accurate daily splits; usage before the first reading is not counted.',
              style: t.textTheme.bodySmall,
            ),
          ]),
        ),
      if (caps.connectedDevices || caps.perDeviceTraffic)
        SectionCard(
          title: 'Connected devices (${r.devices.where((d) => d.device.online).length})',
          icon: Icons.devices_rounded,
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
          child: r.devices.isEmpty
              ? const EmptyState(icon: Icons.devices_other_rounded, title: 'No devices reported')
              : Column(children: [
                  for (final v in r.devices)
                    DeviceTile(
                      device: v.device,
                      trailing: caps.perDeviceTraffic
                          ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                              Text('↓ ${Fmt.bytes(v.today?.rx)}',
                                  style: const TextStyle(color: AppColors.download, fontWeight: FontWeight.w700, fontSize: 12)),
                              Text('↑ ${Fmt.bytes(v.today?.tx)}',
                                  style: const TextStyle(color: AppColors.upload, fontWeight: FontWeight.w700, fontSize: 12)),
                            ])
                          : null,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => DeviceDetailScreen(
                          device: v.device,
                          fromRouter: true,
                          today: v.today,
                          yesterday: v.yesterday,
                        ),
                      )),
                    ),
                ]),
        ),
    ]);
  }

  Widget _cap(String label, bool ok) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.cancel_outlined, color: ok ? AppColors.download : Colors.grey, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          Text(ok ? 'Available' : 'Not supported', style: TextStyle(color: ok ? AppColors.download : Colors.grey, fontSize: 12)),
        ]),
      );

  Widget _totals(BuildContext context, String label, PeriodUsage? u) {
    return Row(children: [
      SizedBox(width: 82, child: Text(label, style: Theme.of(context).textTheme.titleSmall)),
      Expanded(child: MetricTile(label: 'Download', value: Fmt.bytes(u?.rx), icon: Icons.arrow_downward_rounded, color: AppColors.download)),
      const SizedBox(width: 8),
      Expanded(child: MetricTile(label: 'Upload', value: Fmt.bytes(u?.tx), icon: Icons.arrow_upward_rounded, color: AppColors.upload)),
    ]);
  }
}

class _RouterHistory extends StatelessWidget {
  const _RouterHistory();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Router connection history')),
      body: FutureBuilder<List<DeviceEvent>>(
        future: context.read<RouterController>().events(),
        builder: (context, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          if (s.data!.isEmpty) {
            return const EmptyState(icon: Icons.history_rounded, title: 'No history yet');
          }
          return EventList(
            events: s.data!,
            header: const LimitationNote('Recorded when the app reads the router (every minute while this screen is open).'),
          );
        },
      ),
    );
  }
}
