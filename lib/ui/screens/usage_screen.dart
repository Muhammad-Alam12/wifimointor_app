import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../services/report_service.dart';
import '../../state/usage_controller.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'speed_test_screen.dart' show confirmDialog;

class UsageScreen extends StatefulWidget {
  const UsageScreen({super.key});

  @override
  State<UsageScreen> createState() => _UsageScreenState();
}

class _UsageScreenState extends State<UsageScreen> with WidgetsBindingObserver {
  bool _weekly = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => context.read<UsageController>().load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Returning from the Usage Access settings page: reload.
    if (state == AppLifecycleState.resumed && mounted) context.read<UsageController>().load();
  }

  Future<void> _custom(UsageController c) async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now,
      initialDateRange: c.customStart == null
          ? DateTimeRange(start: now.subtract(const Duration(days: 13)), end: now)
          : DateTimeRange(start: c.customStart!, end: c.customEnd ?? now),
    );
    if (r != null) await c.setRange(UsageRange.custom, start: r.start, end: r.end);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<UsageController>();
    final t = Theme.of(context);
    final labels = {
      UsageRange.today: 'Today',
      UsageRange.yesterday: 'Yesterday',
      UsageRange.last7: '7 days',
      UsageRange.last30: '30 days',
      UsageRange.custom: c.range == UsageRange.custom && c.customStart != null
          ? '${Fmt.shortDate(c.customStart!)} – ${Fmt.shortDate(c.customEnd ?? DateTime.now())}'
          : 'Custom',
    };
    final canWeekly = !c.hourly && c.buckets.length > 13;
    final chartBuckets = (_weekly && canWeekly) ? c.weeklyBuckets : c.buckets;

    return Scaffold(
      appBar: AppBar(title: const Text('Usage'), actions: [
        PopupMenuButton<String>(
          onSelected: (v) async {
            if (v == 'export') {
              await ReportService.share('phone_usage', ReportService.phoneUsageCsv(c.buckets, c.samples,
                  source: c.source == UsageSource.android ? 'Android NetworkStatsManager' : 'recorded by app while open'));
            } else if (v == 'clear') {
              if (await confirmDialog(context, 'Clear usage history?',
                  'Usage recorded by this app will be deleted. Android\'s own statistics are not affected.')) {
                await c.clearHistory();
              }
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'export', child: Text('Export usage report')),
            PopupMenuItem(value: 'clear', child: Text('Clear recorded history')),
          ],
        ),
      ]),
      body: PageBody(onRefresh: c.load, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final r in UsageRange.values)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(labels[r]!),
                  selected: c.range == r,
                  onSelected: (_) => r == UsageRange.custom ? _custom(c) : c.setRange(r),
                ),
              ),
          ]),
        ),
        if (!c.hasUsageAccess)
          LimitationNote(
            'Showing only traffic recorded while WiFi Monitor was open. Grant "Usage access" so the app can read '
            'this phone\'s complete Wi-Fi and mobile data history from Android. This is a special permission you '
            'enable in Settings; the app reads only data totals, not which apps or sites you used.',
            icon: Icons.lock_open_rounded,
            action: TextButton(onPressed: c.openUsageAccess, child: const Text('Grant usage access')),
          ),
        if (c.error != null) ErrorBanner(c.error!, onRetry: c.load),
        if (c.loading && c.buckets.isEmpty)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else ...[
          SectionCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('This phone · ${labels[c.range]}', style: t.textTheme.bodySmall),
              const SizedBox(height: 4),
              Text(Fmt.bytes(c.totalRx + c.totalTx),
                  style: t.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              ResponsiveGrid(minTileWidth: 140, children: [
                MetricTile(label: 'Download', value: Fmt.bytes(c.totalRx), icon: Icons.arrow_downward_rounded, color: AppColors.download),
                MetricTile(label: 'Upload', value: Fmt.bytes(c.totalTx), icon: Icons.arrow_upward_rounded, color: AppColors.upload),
                MetricTile(label: 'Wi-Fi', value: Fmt.bytes(c.wifiTotal), icon: Icons.wifi_rounded, color: AppColors.brand),
                MetricTile(
                  label: 'Mobile data',
                  value: c.source == UsageSource.android && !c.mobileSupported ? 'n/a' : Fmt.bytes(c.mobileTotal),
                  icon: Icons.signal_cellular_alt_rounded,
                  color: AppColors.ping,
                ),
              ]),
            ]),
          ),
          SectionCard(
            title: c.hourly ? 'By hour' : (_weekly && canWeekly ? 'By week' : 'By day'),
            icon: Icons.bar_chart_rounded,
            trailing: canWeekly
                ? SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(visualDensity: VisualDensity.compact),
                    segments: const [
                      ButtonSegment(value: false, label: Text('Daily')),
                      ButtonSegment(value: true, label: Text('Weekly')),
                    ],
                    selected: {_weekly},
                    onSelectionChanged: (s) => setState(() => _weekly = s.first),
                  )
                : null,
            child: c.totalRx + c.totalTx == 0
                ? const EmptyState(
                    icon: Icons.insert_chart_outlined_rounded,
                    title: 'No usage recorded for this period',
                    message: 'Data appears here as it is recorded.',
                  )
                : Column(children: [
                    UsageBarChart(buckets: chartBuckets, hourly: c.hourly, weekly: _weekly && canWeekly),
                    const SizedBox(height: 8),
                    const ChartLegend(),
                  ]),
          ),
          if (c.buckets.isNotEmpty && !c.hourly)
            SectionCard(
              title: 'Daily breakdown',
              icon: Icons.table_rows_rounded,
              child: Column(children: [
                for (final b in c.buckets.reversed.where((b) => b.total > 0).take(31))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Expanded(child: Text(Fmt.date(b.start), style: const TextStyle(fontWeight: FontWeight.w600))),
                      _num('↓ ${Fmt.bytes(b.rx)}', AppColors.download),
                      _num('↑ ${Fmt.bytes(b.tx)}', AppColors.upload),
                      SizedBox(width: 74, child: Text(Fmt.bytes(b.total), textAlign: TextAlign.right)),
                    ]),
                  ),
              ]),
            ),
          SectionCard(
            title: 'Sessions recorded by the app',
            icon: Icons.wifi_tethering_rounded,
            child: c.samples.isEmpty
                ? Text('No sessions recorded in this period. The app records usage, with the network name, '
                    'once a minute while it is open.', style: t.textTheme.bodySmall)
                : Column(children: [
                    for (final s in c.samples.take(50))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(s.networkType == 'Mobile data' ? Icons.signal_cellular_alt_rounded : Icons.wifi_rounded),
                        title: Text('${Fmt.dateTime(s.start)} – ${Fmt.time(s.end)}'),
                        subtitle: Text('${s.ssid ?? s.networkType} · ↓ ${Fmt.bytes(s.rxBytes)} ↑ ${Fmt.bytes(s.txBytes)}'),
                        trailing: Text(Fmt.bytes(s.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                  ]),
          ),
          LimitationNote(
            c.source == UsageSource.android
                ? 'Totals come from Android\'s NetworkStatsManager for this phone only. Android stores these in '
                    'roughly 2-hour blocks, so hourly figures are approximate. '
                    '${c.mobileSupported ? '' : 'Mobile data totals are not available on this device. '}'
                    'Usage of other devices on your network is only available from a supported router.'
                : 'Recorded from Android TrafficStats counters while this app is open. Traffic while the app is closed '
                    'is not included unless you grant Usage access. Usage of other devices needs a supported router.',
          ),
        ],
      ]),
    );
  }

  Widget _num(String s, Color c) => SizedBox(
        width: 86,
        child: Text(s, textAlign: TextAlign.right, style: TextStyle(color: c, fontWeight: FontWeight.w600, fontSize: 13)),
      );
}
