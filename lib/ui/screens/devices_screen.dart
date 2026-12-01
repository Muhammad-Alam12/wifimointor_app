import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../../services/report_service.dart';
import '../../state/network_controller.dart';
import '../../state/scanner_controller.dart';
import '../../state/settings_controller.dart';
import '../widgets/common.dart';
import '../widgets/device_tile.dart';
import 'device_detail_screen.dart';
import 'router_screen.dart';
import 'speed_test_screen.dart' show confirmDialog;

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<ScannerController>().loadForCurrentNetwork());
  }

  Future<void> _scan() async {
    final settings = context.read<SettingsController>();
    final scanner = context.read<ScannerController>();
    if (!settings.scanConsent) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.radar_rounded),
          title: const Text('Scan this network?'),
          content: const Text(
            'The scan briefly contacts addresses on your current Wi-Fi network to see which devices respond, '
            'and listens for devices that announce themselves (UPnP). It does not read anyone\'s traffic.\n\n'
            'Only scan networks you own or have permission to scan. Results stay on this phone.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('I have permission, scan')),
          ],
        ),
      );
      if (ok != true) return;
      await settings.setScanConsent(true);
    }
    await scanner.scan();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ScannerController>();
    final net = context.watch<NetworkController>().snapshot;
    final t = Theme.of(context);
    final onWifi = net?.onWifi == true;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Devices'),
        actions: [
          IconButton(
            tooltip: 'Connection history',
            icon: const Icon(Icons.history_rounded),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _NetworkHistoryScreen())),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'report') {
                final ev = await c.networkEvents();
                await ReportService.share('devices', ReportService.devicesCsv(c.devices, ev));
              } else if (v == 'clear') {
                if (await confirmDialog(context, 'Clear device history?', 'All discovered devices and their history will be deleted.')) {
                  await c.clearHistory();
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'report', child: Text('Export device report')),
              PopupMenuItem(value: 'clear', child: Text('Clear device history')),
            ],
          ),
        ],
      ),
      body: PageBody(children: [
        SectionCard(
          child: Column(children: [
            _Radar(active: c.scanning, progress: c.progress?.fraction),
            const SizedBox(height: 8),
            if (c.scanning && c.progress != null) ...[
              Text('${c.progress!.stage} · ${c.progress!.found} found', style: t.textTheme.bodyMedium),
              const SizedBox(height: 4),
              Text('${c.progress!.probed} / ${c.progress!.total} addresses', style: t.textTheme.bodySmall),
            ] else ...[
              Text(
                c.devices.isEmpty ? 'No scan yet' : '${c.onlineCount} online · ${c.devices.length} known',
                style: t.textTheme.titleMedium,
              ),
              if (c.lastScanAt != null)
                Text('Last scan ${Fmt.relative(c.lastScanAt)}${c.lastScan != null ? ' · ${c.lastScan!.cidr} · ${Fmt.duration(c.lastScan!.duration)}' : ''}',
                    style: t.textTheme.bodySmall),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: c.scanning
                  ? OutlinedButton.icon(onPressed: c.cancel, icon: const Icon(Icons.stop_rounded), label: const Text('Stop scan'))
                  : FilledButton.icon(
                      onPressed: onWifi ? _scan : null,
                      icon: const Icon(Icons.radar_rounded),
                      label: Text(c.lastScan == null ? 'Scan network' : 'Scan again'),
                    ),
            ),
            if (!onWifi) ...[
              const SizedBox(height: 10),
              const LimitationNote('Connect to a Wi-Fi network to discover devices on it.', icon: Icons.wifi_off_rounded),
            ],
          ]),
        ),
        if (c.error != null) ErrorBanner(c.error!, onRetry: onWifi ? _scan : null),
        if (c.lastScan != null)
          _IncompleteNotice(limitations: c.lastScan!.limitations),
        if (c.newCount > 0)
          LimitationNote('${c.newCount} new device${c.newCount == 1 ? '' : 's'} detected since the previous scan.',
              icon: Icons.fiber_new_rounded),
        SectionCard(
          title: 'Devices on this network',
          icon: Icons.devices_rounded,
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
          child: c.devices.isEmpty
              ? EmptyState(
                  icon: Icons.devices_other_rounded,
                  title: c.lastScan == null ? 'Nothing scanned yet' : 'No devices responded',
                  message: c.lastScan == null
                      ? 'Run a scan to discover devices that respond on your Wi-Fi.'
                      : 'Devices may be asleep or block discovery. Router monitoring can list every connected device.',
                )
              : Column(children: [
                  for (final d in c.devices)
                    DeviceTile(
                      device: d,
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => DeviceDetailScreen(device: d, fromRouter: false),
                      )),
                    ),
                ]),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.router_rounded),
            title: const Text('Router monitoring'),
            subtitle: const Text('Complete device list and per-device usage from a supported router'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RouterScreen())),
          ),
        ),
      ]),
    );
  }
}

class _IncompleteNotice extends StatelessWidget {
  const _IncompleteNotice({required this.limitations});
  final List<String> limitations;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.ping.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.ping.withValues(alpha: 0.35)),
      ),
      child: Theme(
        data: t.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          leading: const Icon(Icons.warning_amber_rounded, color: AppColors.ping),
          title: const Text('This scan may be incomplete', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: const Text('Tap to see why'),
          children: [
            for (final l in limitations)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('•  '),
                  Expanded(child: Text(l, style: t.textTheme.bodySmall)),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

/// Animated radar sweep shown while scanning.
class _Radar extends StatefulWidget {
  const _Radar({required this.active, this.progress});
  final bool active;
  final double? progress;

  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 2));

  @override
  void initState() {
    super.initState();
    if (widget.active) _a.repeat();
  }

  @override
  void didUpdateWidget(covariant _Radar old) {
    super.didUpdateWidget(old);
    if (widget.active && !_a.isAnimating) _a.repeat();
    if (!widget.active && _a.isAnimating) _a.stop();
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: 150,
      height: 150,
      child: AnimatedBuilder(
        animation: _a,
        builder: (_, _) => CustomPaint(
          painter: _RadarPainter(angle: _a.value * 2 * math.pi, color: c, active: widget.active),
          child: Center(
            child: Icon(widget.active ? Icons.wifi_find_rounded : Icons.radar_rounded, size: 34, color: c),
          ),
        ),
      ),
    );
  }
}

class _RadarPainter extends CustomPainter {
  _RadarPainter({required this.angle, required this.color, required this.active});
  final double angle;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width / 2;
    final ring = Paint()
      ..color = color.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final f in [0.35, 0.68, 1.0]) {
      canvas.drawCircle(center, r * f - 1, ring);
    }
    if (!active) return;
    final rect = Rect.fromCircle(center: center, radius: r);
    final sweep = Paint()
      ..shader = SweepGradient(
        colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.45)],
        stops: const [0.75, 1.0],
        transform: GradientRotation(angle),
      ).createShader(rect);
    canvas.drawCircle(center, r, sweep);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) => old.angle != angle || old.active != active || old.color != color;
}

class _NetworkHistoryScreen extends StatelessWidget {
  const _NetworkHistoryScreen();

  @override
  Widget build(BuildContext context) {
    final c = context.read<ScannerController>();
    return Scaffold(
      appBar: AppBar(title: const Text('Connection history')),
      body: FutureBuilder<List<DeviceEvent>>(
        future: c.networkEvents(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final ev = snap.data!;
          if (ev.isEmpty) {
            return const EmptyState(
              icon: Icons.history_rounded,
              title: 'No history yet',
              message: 'Devices appearing and disappearing between scans are recorded here.',
            );
          }
          return EventList(events: ev, header: const LimitationNote(
            'History is based on what each scan could see. A device that ignored a scan is logged as having left, '
            'even if it stayed connected.',
          ));
        },
      ),
    );
  }
}

class EventList extends StatelessWidget {
  const EventList({super.key, required this.events, this.header});
  final List<DeviceEvent> events;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: events.length + (header == null ? 0 : 1),
      separatorBuilder: (_, _) => const Divider(),
      itemBuilder: (context, i) {
        if (header != null && i == 0) return Padding(padding: const EdgeInsets.only(bottom: 8), child: header);
        final e = events[i - (header == null ? 0 : 1)];
        final (icon, color, verb) = switch (e.kind) {
          'new' => (Icons.fiber_new_rounded, AppColors.ping, 'New device detected'),
          'joined' => (Icons.login_rounded, AppColors.download, 'Appeared'),
          _ => (Icons.logout_rounded, Colors.grey, 'No longer seen'),
        };
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: color),
          title: Text(e.label),
          subtitle: Text('$verb · via ${e.source == 'router' ? 'router' : 'scan'}'),
          trailing: Text(Fmt.dateTime(e.at), style: Theme.of(context).textTheme.bodySmall),
        );
      },
    );
  }
}
