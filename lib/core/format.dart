import 'package:intl/intl.dart';

/// Formatting helpers shared across the app. All byte figures use
/// decimal units (1 MB = 1,000,000 bytes), matching Android's data usage screens.
class Fmt {
  Fmt._();

  static String bytes(num? value, {int decimals = 1}) {
    if (value == null) return '—';
    final v = value.toDouble();
    if (v < 0) return '—';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var i = 0;
    var x = v;
    while (x >= 1000 && i < units.length - 1) {
      x /= 1000;
      i++;
    }
    final d = i == 0 ? 0 : decimals;
    return '${x.toStringAsFixed(d)} ${units[i]}';
  }

  /// Bits per second to a human readable rate.
  static String bitrate(num? bitsPerSecond) {
    if (bitsPerSecond == null) return '—';
    final b = bitsPerSecond.toDouble();
    if (b >= 1e9) return '${(b / 1e9).toStringAsFixed(2)} Gbps';
    if (b >= 1e6) return '${(b / 1e6).toStringAsFixed(b >= 1e8 ? 0 : 1)} Mbps';
    if (b >= 1e3) return '${(b / 1e3).toStringAsFixed(0)} Kbps';
    return '${b.toStringAsFixed(0)} bps';
  }

  static String mbps(double? mbps) {
    if (mbps == null) return '—';
    if (mbps >= 100) return mbps.toStringAsFixed(0);
    if (mbps >= 10) return mbps.toStringAsFixed(1);
    return mbps.toStringAsFixed(2);
  }

  static String ms(double? v) => v == null ? '—' : '${v.toStringAsFixed(v < 10 ? 1 : 0)} ms';

  static String dateTime(DateTime? t) =>
      t == null ? '—' : DateFormat('MMM d, y • HH:mm').format(t.toLocal());

  static String date(DateTime t) => DateFormat('EEE, MMM d').format(t);

  static String shortDate(DateTime t) => DateFormat('MMM d').format(t);

  static String time(DateTime t) => DateFormat('HH:mm').format(t);

  static String relative(DateTime? t, {DateTime? now}) {
    if (t == null) return '—';
    final n = now ?? DateTime.now();
    final d = n.difference(t);
    if (d.inSeconds < 60) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    if (d.inDays < 7) return '${d.inDays} d ago';
    return shortDate(t);
  }

  static String duration(Duration d) {
    if (d.inMinutes >= 1) return '${d.inMinutes}m ${d.inSeconds % 60}s';
    return '${(d.inMilliseconds / 1000).toStringAsFixed(1)} s';
  }
}
