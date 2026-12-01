import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/signal.dart';
import '../../core/theme.dart';
import '../../services/native_bridge.dart';
import '../../state/signal_controller.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

class SignalScreen extends StatefulWidget {
  const SignalScreen({super.key});

  @override
  State<SignalScreen> createState() => _SignalScreenState();
}

class _SignalScreenState extends State<SignalScreen> {
  late final SignalController _c;

  @override
  void initState() {
    super.initState();
    _c = SignalController(context.read<NetworkPlatform>())..start();
  }

  @override
  void dispose() {
    _c.dispose(); // stops polling
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _c,
      child: Scaffold(
        appBar: AppBar(title: const Text('Live signal')),
        body: Consumer<SignalController>(builder: (context, c, _) {
          final s = c.latest;
          final t = Theme.of(context);
          if (s == null) return const Center(child: CircularProgressIndicator());
          if (!s.onWifi || s.rssi == null) {
            return EmptyState(
              icon: Icons.wifi_off_rounded,
              title: 'Not connected to Wi-Fi',
              message: 'Connect to a Wi-Fi network to monitor its signal.',
              action: OutlinedButton(
                onPressed: context.read<NetworkPlatform>().openWifiSettings,
                child: const Text('Wi-Fi settings'),
              ),
            );
          }
          final level = SignalMath.level(s.rssi!);
          final color = AppColors.forSignal(level);
          return PageBody(children: [
            SectionCard(
              child: Column(children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.ssid ?? 'Wi-Fi', style: t.textTheme.titleMedium, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 6),
                      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 300),
                          style: t.textTheme.displaySmall!.copyWith(fontWeight: FontWeight.w800, color: color),
                          child: Text('${s.rssi}'),
                        ),
                        const SizedBox(width: 6),
                        Text('dBm', style: t.textTheme.titleMedium),
                      ]),
                    ]),
                  ),
                  StatusPill(SignalMath.levelLabel(level), color: color, icon: Icons.circle),
                ]),
                const SizedBox(height: 14),
                _QualityScale(rssi: s.rssi!),
              ]),
            ),
            SectionCard(
              title: 'Signal over time',
              icon: Icons.show_chart_rounded,
              trailing: Text('updates every 2 s', style: t.textTheme.bodySmall),
              child: Column(children: [
                SignalLineChart(points: c.points),
                const SizedBox(height: 8),
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  _stat(context, 'Min', c.minRssi?.toString()),
                  _stat(context, 'Avg', c.avgRssi?.toStringAsFixed(0)),
                  _stat(context, 'Max', c.maxRssi?.toString()),
                ]),
              ]),
            ),
            SectionCard(
              title: 'Radio details',
              icon: Icons.settings_input_antenna_rounded,
              child: Column(children: [
                InfoRow('Signal quality', '${SignalMath.qualityPercent(s.rssi!)} %'),
                InfoRow('Band', s.band),
                InfoRow('Frequency', s.frequency == null ? null : '${s.frequency} MHz'),
                InfoRow('Channel', s.channel?.toString()),
                InfoRow('Link speed', s.linkSpeedMbps == null ? null : '${s.linkSpeedMbps} Mbps'),
                if (s.txLinkSpeedMbps != null) InfoRow('Transmit rate', '${s.txLinkSpeedMbps} Mbps'),
                if (s.rxLinkSpeedMbps != null) InfoRow('Receive rate', '${s.rxLinkSpeedMbps} Mbps'),
                if (s.wifiStandard != null) InfoRow('Wi-Fi standard', s.wifiStandard),
              ]),
            ),
            LimitationNote(
              level == SignalLevel.weak || level == SignalLevel.fair
                  ? 'Tip: move closer to the router, avoid walls and metal, or switch to 2.4 GHz for range '
                      '(5/6 GHz is faster but shorter-range).'
                  : 'Signal is read from Android every 2 seconds only while this screen is open, to save battery.',
              icon: Icons.lightbulb_outline_rounded,
            ),
          ]);
        }),
      ),
    );
  }

  Widget _stat(BuildContext context, String label, String? v) => Column(children: [
        Text(v == null ? '—' : '$v dBm', style: Theme.of(context).textTheme.titleSmall),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

class _QualityScale extends StatelessWidget {
  const _QualityScale({required this.rssi});
  final int rssi;

  @override
  Widget build(BuildContext context) {
    final levels = SignalLevel.values.reversed.toList(); // weak .. excellent
    final current = SignalMath.level(rssi);
    return Row(children: [
      for (final l in levels)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Column(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                height: 8,
                decoration: BoxDecoration(
                  color: AppColors.forSignal(l).withValues(alpha: l == current ? 1 : 0.25),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                SignalMath.levelLabel(l),
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: l == current ? FontWeight.w800 : FontWeight.w400,
                    ),
              ),
            ]),
          ),
        ),
    ]);
  }
}
