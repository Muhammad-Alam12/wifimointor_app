import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Large animated gauge. The scale is piecewise so 1-1000 Mbps all read well.
class Speedometer extends StatelessWidget {
  const Speedometer({
    super.key,
    required this.value,
    required this.color,
    required this.label,
    this.caption,
    this.size = 280,
  });

  final double? value; // Mbps, null = idle
  final Color color;
  final String label;
  final String? caption;
  final double size;

  static const ticks = [0.0, 5, 10, 25, 50, 100, 250, 500, 1000];

  /// Maps Mbps to 0..1 along the dial.
  static double fraction(double mbps) {
    if (mbps <= 0) return 0;
    for (var i = 1; i < ticks.length; i++) {
      if (mbps <= ticks[i]) {
        final lo = ticks[i - 1].toDouble(), hi = ticks[i].toDouble();
        return ((i - 1) + (mbps - lo) / (hi - lo)) / (ticks.length - 1);
      }
    }
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: fraction(value ?? 0)),
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      builder: (context, f, _) {
        return SizedBox(
          width: size,
          height: size * 0.82,
          child: CustomPaint(
            painter: _GaugePainter(
              fraction: f,
              color: color,
              track: t.brightness == Brightness.dark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
              tickColor: t.textTheme.bodySmall!.color!.withValues(alpha: 0.6),
            ),
            child: Padding(
              padding: EdgeInsets.only(top: size * 0.28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    value == null ? '—' : _fmt(value!),
                    key: ValueKey(value == null),
                    style: t.textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      letterSpacing: -1,
                    ),
                  ),
                ),
                Text('Mbps', style: t.textTheme.titleSmall?.copyWith(color: t.textTheme.bodySmall?.color)),
                const SizedBox(height: 6),
                Text(label, style: t.textTheme.labelLarge?.copyWith(color: color, fontWeight: FontWeight.w700)),
                if (caption != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(caption!, style: t.textTheme.bodySmall, textAlign: TextAlign.center),
                  ),
              ]),
            ),
          ),
        );
      },
    );
  }

  static String _fmt(double v) => v >= 100 ? v.toStringAsFixed(0) : (v >= 10 ? v.toStringAsFixed(1) : v.toStringAsFixed(2));
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({required this.fraction, required this.color, required this.track, required this.tickColor});
  final double fraction;
  final Color color;
  final Color track;
  final Color tickColor;

  static const start = math.pi * 0.75;
  static const sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.width / 2);
    final r = size.width / 2 - 18;
    final rect = Rect.fromCircle(center: c, radius: r);
    final stroke = size.width * 0.055;

    canvas.drawArc(rect, start, sweep, false,
        Paint()
          ..color = track
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round);

    if (fraction > 0.001) {
      final shader = SweepGradient(
        startAngle: start,
        endAngle: start + sweep,
        colors: [color.withValues(alpha: 0.35), color],
        transform: const GradientRotation(0),
      ).createShader(rect);
      canvas.drawArc(rect, start, sweep * fraction, false,
          Paint()
            ..shader = shader
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round);
      // Glow dot at the needle tip.
      final a = start + sweep * fraction;
      final tip = c + Offset(math.cos(a), math.sin(a)) * r;
      canvas.drawCircle(tip, stroke * 0.75, Paint()..color = color.withValues(alpha: 0.25));
      canvas.drawCircle(tip, stroke * 0.42, Paint()..color = Colors.white);
    }

    // Tick labels.
    final n = Speedometer.ticks.length;
    for (var i = 0; i < n; i++) {
      final a = start + sweep * i / (n - 1);
      final p = c + Offset(math.cos(a), math.sin(a)) * (r - stroke - 14);
      final v = Speedometer.ticks[i];
      final tp = TextPainter(
        text: TextSpan(
          text: v >= 1000 ? '1G' : v.toStringAsFixed(0),
          style: TextStyle(fontSize: 11, color: tickColor, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) =>
      old.fraction != fraction || old.color != color || old.track != track;
}
