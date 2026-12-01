import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../../data/repositories/repositories.dart';
import '../../state/router_controller.dart';
import '../../state/scanner_controller.dart';
import '../../state/usage_controller.dart';
import '../widgets/common.dart';
import '../widgets/device_tile.dart';
import 'devices_screen.dart' show EventList;

class DeviceDetailScreen extends StatefulWidget {
  const DeviceDetailScreen({super.key, required this.device, required this.fromRouter, this.today, this.yesterday});
  final NetworkDevice device;
  final bool fromRouter;
  final PeriodUsage? today;
  final PeriodUsage? yesterday;

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen> {
  late NetworkDevice _d = widget.device;
  late Future<List<DeviceEvent>> _events;
  DateTime? _pickedDay;
  PeriodUsage? _pickedUsage;

  @override
  void initState() {
    super.initState();
    _events = widget.fromRouter
        ? context.read<RouterController>().eventsFor(_d)
        : context.read<ScannerController>().eventsFor(_d);
  }

  Future<void> _rename() async {
    final ctl = TextEditingController(text: _d.customName ?? '');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Device name'),
        content: TextField(controller: ctl, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Living room TV')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Save')),
        ],
      ),
    );
    if (name == null || !mounted) return;
    await context.read<ScannerController>().rename(_d, name);
    setState(() => _d = _d.copyWith(customName: name));
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      firstDate: now.subtract(const Duration(days: 120)),
      lastDate: now,
      initialDate: _pickedDay ?? now,
    );
    if (day == null || !mounted || _d.mac == null) return;
    final start = UsageMath.dayStart(day);
    final u = await context.read<RouterController>().deviceUsage(_d.mac!, start, start.add(const Duration(days: 1)));
    setState(() {
      _pickedDay = start;
      _pickedUsage = u;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final t = Theme.of(context);
    final router = context.watch<RouterController>();
    final perDevice = widget.fromRouter && (router.reading?.capabilities.perDeviceTraffic ?? false);
    return Scaffold(
      appBar: AppBar(title: Text(d.displayName), actions: [
        IconButton(tooltip: 'Rename', onPressed: _rename, icon: const Icon(Icons.edit_outlined)),
      ]),
      body: PageBody(children: [
        SectionCard(
          child: Row(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: t.colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(deviceIcon(d), color: t.colorScheme.primary, size: 30),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.displayName, style: t.textTheme.titleLarge),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  StatusPill(d.online ? 'Online' : 'Offline',
                      color: d.online ? AppColors.download : Colors.grey, icon: Icons.circle),
                  if (d.isNew) const StatusPill('New', color: AppColors.ping),
                ]),
              ]),
            ),
          ]),
        ),
        if (widget.fromRouter)
          SectionCard(
            title: 'Usage (from router)',
            icon: Icons.data_usage_rounded,
            child: perDevice
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _UsageBlock('Today', widget.today),
                    const Divider(height: 20),
                    _UsageBlock('Yesterday', widget.yesterday),
                    if (_pickedDay != null) ...[
                      const Divider(height: 20),
                      _UsageBlock(Fmt.date(_pickedDay!), _pickedUsage),
                    ],
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _pickDay,
                      icon: const Icon(Icons.calendar_month_rounded),
                      label: const Text('Check another date'),
                    ),
                  ])
                : const LimitationNote(
                    'Your router does not provide per-device traffic statistics, so usage for this device is not '
                    'available. On OpenWrt, install the "nlbwmon" (Bandwidth Monitor) package.'),
          )
        else
          const LimitationNote(
            'Per-device data usage cannot be measured by scanning. It is only available from a supported router '
            '(see Router monitoring).',
            icon: Icons.data_usage_rounded,
          ),
        SectionCard(
          title: 'Details',
          icon: Icons.info_outline_rounded,
          child: Column(children: [
            InfoRow('IP address', d.ip),
            InfoRow('MAC address', d.mac,
                hint: d.mac == null ? 'Android 10+ does not let apps read other devices\' MAC addresses' : null),
            InfoRow('Manufacturer', d.vendor,
                hint: d.vendor == null ? 'Needs a non-randomised MAC address or UPnP info' : null),
            if (d.hostname != null) InfoRow('Reported name', d.hostname),
            if (d.model != null) InfoRow('Model (UPnP)', d.model),
            InfoRow('First detected', Fmt.dateTime(d.firstSeen)),
            InfoRow('Last detected', Fmt.dateTime(d.lastSeen)),
            InfoRow('Found by', d.sources.map(_sourceLabel).join(', ')),
            if (d.openPorts.isNotEmpty) InfoRow('Responded on port', d.openPorts.join(', ')),
          ]),
        ),
        SectionCard(
          title: 'Connection history',
          icon: Icons.history_rounded,
          child: FutureBuilder<List<DeviceEvent>>(
            future: _events,
            builder: (context, snap) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final ev = snap.data!;
              if (ev.isEmpty) return const Text('No events recorded yet.');
              return SizedBox(height: (ev.length.clamp(1, 6)) * 72.0, child: EventList(events: ev));
            },
          ),
        ),
      ]),
    );
  }

  static String _sourceLabel(String s) => switch (s) {
        DiscoverySource.tcpProbe => 'network probe',
        DiscoverySource.arp => 'neighbour table',
        DiscoverySource.ssdp => 'UPnP announcement',
        DiscoverySource.router => 'router',
        DiscoverySource.self => 'this phone',
        DiscoverySource.gateway => 'default gateway',
        _ => s,
      };
}

class _UsageBlock extends StatelessWidget {
  const _UsageBlock(this.label, this.usage);
  final String label;
  final PeriodUsage? usage;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final u = usage;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: t.textTheme.titleSmall),
      const SizedBox(height: 8),
      if (u == null || (u.firstReading == null && u.total == 0))
        Text('No router readings for this period.', style: t.textTheme.bodySmall)
      else ...[
        Row(children: [
          Expanded(child: MetricTile(label: 'Download', value: Fmt.bytes(u.rx), icon: Icons.arrow_downward_rounded, color: AppColors.download)),
          const SizedBox(width: 10),
          Expanded(child: MetricTile(label: 'Upload', value: Fmt.bytes(u.tx), icon: Icons.arrow_upward_rounded, color: AppColors.upload)),
        ]),
        if (!u.complete && u.firstReading != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Counted from ${Fmt.time(u.firstReading!)} (first reading in this period).', style: t.textTheme.bodySmall),
          ),
      ],
    ]);
  }
}
