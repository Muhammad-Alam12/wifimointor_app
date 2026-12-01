import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../../services/report_service.dart';
import '../../services/speed_test_service.dart';
import '../../state/network_controller.dart';
import '../../state/speed_test_controller.dart';
import '../widgets/common.dart';
import '../widgets/speedometer.dart';

class SpeedTestScreen extends StatelessWidget {
  const SpeedTestScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<SpeedTestController>();
    final p = c.progress;
    final net = context.watch<NetworkController>().snapshot;
    final t = Theme.of(context);

    final (gaugeValue, gaugeColor, gaugeLabel) = switch (p.phase) {
      SpeedPhase.download => (p.liveMbps, AppColors.download, 'Downloading'),
      SpeedPhase.upload => (p.liveMbps, AppColors.upload, 'Uploading'),
      SpeedPhase.latency => (null, AppColors.ping, 'Measuring ping'),
      SpeedPhase.connecting => (null, AppColors.brand, 'Connecting to server'),
      SpeedPhase.done => (p.downloadMbps, AppColors.download, 'Download result'),
      SpeedPhase.failed => (null, AppColors.danger, 'Test failed'),
      SpeedPhase.cancelled => (null, Colors.grey, 'Stopped'),
      SpeedPhase.idle => (null, AppColors.brand, 'Ready'),
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Speed test')),
      body: PageBody(children: [
        SectionCard(
          child: Column(children: [
            Center(
              child: LayoutBuilder(
                builder: (context, cons) => Speedometer(
                  value: gaugeValue,
                  color: gaugeColor,
                  label: gaugeLabel,
                  caption: p.serverLocation,
                  size: cons.maxWidth.clamp(220, 340),
                ),
              ),
            ),
            if (c.running) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: p.progress),
                  duration: const Duration(milliseconds: 250),
                  builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6),
                ),
              ),
              const SizedBox(height: 6),
              Text('${(p.progress * 100).round()}% · ${Fmt.duration(p.elapsed)}', style: t.textTheme.bodySmall),
            ],
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: _Metric('Download', p.downloadMbps, 'Mbps', Icons.arrow_downward_rounded, AppColors.download,
                  active: p.phase == SpeedPhase.download)),
              const SizedBox(width: 10),
              Expanded(child: _Metric('Upload', p.uploadMbps, 'Mbps', Icons.arrow_upward_rounded, AppColors.upload,
                  active: p.phase == SpeedPhase.upload)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _Metric('Ping', p.pingMs, 'ms', Icons.timer_outlined, AppColors.ping,
                  active: p.phase == SpeedPhase.latency, decimals: true)),
              const SizedBox(width: 10),
              Expanded(child: _Metric('Jitter', p.jitterMs, 'ms', Icons.ssid_chart_rounded, AppColors.teal,
                  active: p.phase == SpeedPhase.latency, decimals: true)),
            ]),
            if (p.phase == SpeedPhase.failed && p.error != null) ...[
              const SizedBox(height: 14),
              ErrorBanner(p.error!),
            ],
            if (p.phase == SpeedPhase.cancelled) ...[
              const SizedBox(height: 14),
              const LimitationNote('Test stopped. Partial results are not saved.'),
            ],
            if (p.phase == SpeedPhase.done) ...[
              const SizedBox(height: 14),
              Text(
                'Completed in ${Fmt.duration(p.elapsed)} · ${Fmt.bytes(p.downloadedBytes + p.uploadedBytes)} transferred',
                style: t.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: c.running
                  ? OutlinedButton.icon(
                      onPressed: c.stop,
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('Stop test'),
                    )
                  : FilledButton.icon(
                      onPressed: c.start,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(p.phase == SpeedPhase.idle ? 'Start test' : 'Test again'),
                    ),
            ),
            if (!c.running && net?.transport == 'cellular') ...[
              const SizedBox(height: 10),
              const LimitationNote(
                'You are on mobile data. A test can use 100 MB or more on fast connections.',
                icon: Icons.data_usage_rounded,
              ),
            ],
          ]),
        ),
        _History(controller: c),
        const LimitationNote(
          'Measured with real HTTPS transfers to Cloudflare\'s nearest speed test server '
          '(speed.cloudflare.com) using parallel connections for about 10 s each way. Ping is the TCP '
          'connection round-trip time. '
          'Results vary with server load, Wi-Fi signal and other devices using the network.',
        ),
      ]),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value, this.unit, this.icon, this.color, {this.active = false, this.decimals = false});
  final String label;
  final double? value;
  final String unit;
  final IconData icon;
  final Color color;
  final bool active;
  final bool decimals;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: active ? color : Colors.transparent, width: 1.5),
      ),
      child: MetricTile(
        label: label,
        value: value == null ? '—' : (decimals ? value!.toStringAsFixed(value! < 10 ? 1 : 0) : Fmt.mbps(value)),
        unit: unit,
        icon: icon,
        color: color,
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.controller});
  final SpeedTestController controller;

  @override
  Widget build(BuildContext context) {
    final h = controller.history;
    final t = Theme.of(context);
    return SectionCard(
      title: 'History',
      icon: Icons.history_rounded,
      trailing: h.isEmpty
          ? null
          : PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'export') {
                  await ReportService.share('speed_tests', ReportService.speedCsv(h));
                } else if (v == 'clear') {
                  final ok = await confirmDialog(context, 'Clear speed test history?', 'All saved results will be deleted.');
                  if (ok) await controller.clearHistory();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'export', child: Text('Export CSV')),
                PopupMenuItem(value: 'clear', child: Text('Clear history')),
              ],
            ),
      child: h.isEmpty
          ? const EmptyState(icon: Icons.speed_rounded, title: 'No tests yet', message: 'Completed tests appear here.')
          : Column(children: [
              for (final r in h.take(30))
                Dismissible(
                  key: ValueKey(r.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 16),
                    child: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                  ),
                  onDismissed: (_) => controller.deleteResult(r),
                  child: _HistoryRow(r: r, t: t),
                ),
            ]),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.r, required this.t});
  final SpeedTestResult r;
  final ThemeData t;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(
          flex: 4,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(Fmt.dateTime(r.startedAt), style: t.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
            Text(
              [r.ssid ?? r.connectionType, if (r.serverLocation != null) r.serverLocation!].join(' · '),
              style: t.textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ]),
        ),
        _val('↓', r.downloadMbps, AppColors.download),
        _val('↑', r.uploadMbps, AppColors.upload),
        SizedBox(
          width: 54,
          child: Text(r.pingMs == null ? '—' : '${r.pingMs!.toStringAsFixed(0)} ms',
              textAlign: TextAlign.right, style: t.textTheme.bodySmall),
        ),
      ]),
    );
  }

  Widget _val(String a, double? v, Color c) => SizedBox(
        width: 64,
        child: Text('$a ${Fmt.mbps(v)}',
            textAlign: TextAlign.right, style: TextStyle(color: c, fontWeight: FontWeight.w700)),
      );
}

Future<bool> confirmDialog(BuildContext context, String title, String body) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
      ],
    ),
  );
  return r ?? false;
}
