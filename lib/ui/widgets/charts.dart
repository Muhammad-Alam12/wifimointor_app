import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import '../../state/signal_controller.dart';

/// Stacked bar chart: download (green) + upload (violet) per bucket.
class UsageBarChart extends StatelessWidget {
  const UsageBarChart({super.key, required this.buckets, required this.hourly, this.weekly = false, this.height = 220});
  final List<UsageBucket> buckets;
  final bool hourly;
  final bool weekly;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final maxV = buckets.fold<int>(0, (m, b) => b.total > m ? b.total : m).toDouble();
    final top = maxV <= 0 ? 1.0 : maxV * 1.15;
    final labelEvery = (buckets.length / 7).ceil().clamp(1, 1000);
    final barWidth = (buckets.length > 20 ? 6.0 : (buckets.length > 10 ? 10.0 : 16.0));
    return SizedBox(
      height: height,
      child: BarChart(
        BarChartData(
          maxY: top,
          alignment: BarChartAlignment.spaceAround,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: top / 4,
            getDrawingHorizontalLine: (_) => FlLine(color: t.dividerColor, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 52,
                interval: top / 4,
                getTitlesWidget: (v, meta) => Text(
                  v == 0 ? '0' : Fmt.bytes(v, decimals: 0),
                  style: t.textTheme.labelSmall,
                ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                getTitlesWidget: (v, meta) {
                  final i = v.toInt();
                  if (i < 0 || i >= buckets.length || i % labelEvery != 0) return const SizedBox.shrink();
                  final d = buckets[i].start;
                  final s = hourly
                      ? DateFormat('HH').format(d)
                      : weekly
                          ? DateFormat('d MMM').format(d)
                          : (buckets.length <= 7 ? DateFormat('EEE').format(d) : DateFormat('d/M').format(d));
                  return Padding(padding: const EdgeInsets.only(top: 6), child: Text(s, style: t.textTheme.labelSmall));
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => t.colorScheme.inverseSurface,
              getTooltipItem: (group, gi, rod, ri) {
                final b = buckets[group.x];
                final when = hourly
                    ? '${DateFormat('HH:mm').format(b.start)}–${DateFormat('HH:mm').format(b.end)}'
                    : weekly
                        ? 'Week of ${DateFormat('MMM d').format(b.start)}'
                        : DateFormat('EEE, MMM d').format(b.start);
                return BarTooltipItem(
                  '$when\n↓ ${Fmt.bytes(b.rx)}  ↑ ${Fmt.bytes(b.tx)}',
                  TextStyle(color: t.colorScheme.onInverseSurface, fontSize: 12, fontWeight: FontWeight.w600),
                );
              },
            ),
          ),
          barGroups: [
            for (var i = 0; i < buckets.length; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                  toY: buckets[i].total.toDouble(),
                  width: barWidth,
                  borderRadius: BorderRadius.circular(4),
                  rodStackItems: [
                    BarChartRodStackItem(0, buckets[i].rx.toDouble(), AppColors.download),
                    BarChartRodStackItem(buckets[i].rx.toDouble(), buckets[i].total.toDouble(), AppColors.upload),
                  ],
                  color: Colors.transparent,
                ),
              ]),
          ],
        ),
        duration: const Duration(milliseconds: 350),
      ),
    );
  }
}

/// Live RSSI line (dBm) for the signal monitor.
class SignalLineChart extends StatelessWidget {
  const SignalLineChart({super.key, required this.points, this.height = 200});
  final List<SignalPoint> points;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (points.isEmpty) {
      return SizedBox(height: height, child: const Center(child: Text('Waiting for signal readings…')));
    }
    final t0 = points.first.at;
    final spots = [
      for (final p in points) FlSpot(p.at.difference(t0).inMilliseconds / 1000, p.rssi.toDouble()),
    ];
    final maxX = spots.last.x < 60 ? 60.0 : spots.last.x;
    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minY: -100,
          maxY: -30,
          minX: spots.last.x < 60 ? 0 : spots.first.x,
          maxX: maxX,
          clipData: const FlClipData.all(),
          gridData: FlGridData(
            drawVerticalLine: false,
            horizontalInterval: 10,
            getDrawingHorizontalLine: (v) => FlLine(
              color: (v == -55 || v == -67 || v == -75) ? t.colorScheme.primary.withValues(alpha: 0.25) : t.dividerColor,
              strokeWidth: 1,
              dashArray: [4, 4],
            ),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 10,
                reservedSize: 40,
                getTitlesWidget: (v, m) => Text(v.toStringAsFixed(0), style: t.textTheme.labelSmall),
              ),
            ),
          ),
          lineTouchData: const LineTouchData(enabled: false),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              curveSmoothness: 0.25,
              preventCurveOverShooting: true,
              color: t.colorScheme.primary,
              barWidth: 3,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                applyCutOffY: true,
                cutOffY: -100,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [t.colorScheme.primary.withValues(alpha: 0.30), t.colorScheme.primary.withValues(alpha: 0.0)],
                ),
              ),
            ),
          ],
        ),
        duration: Duration.zero,
      ),
    );
  }
}

class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key});

  @override
  Widget build(BuildContext context) {
    Widget item(Color c, String s) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 6),
          Text(s, style: Theme.of(context).textTheme.labelMedium),
        ]);
    return Wrap(spacing: 16, children: [item(AppColors.download, 'Download'), item(AppColors.upload, 'Upload')]);
  }
}
