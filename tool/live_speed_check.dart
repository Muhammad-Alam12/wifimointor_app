// Runs the app's real speed test engine against speed.cloudflare.com from a
// desktop/CI machine: `dart run tool/live_speed_check.dart`.
import 'package:wifi_monitor/services/speed_test_service.dart';

Future<void> main() async {
  final e = SpeedTestEngine(config: const SpeedTestConfig(downloadDuration: Duration(seconds: 6), uploadDuration: Duration(seconds: 6)));
  final r = await e.run();
  await e.dispose();
  print('phase=${r.phase} server=${r.serverLocation} ping=${r.pingMs?.toStringAsFixed(1)}ms '
      'jitter=${r.jitterMs?.toStringAsFixed(1)}ms down=${r.downloadMbps?.toStringAsFixed(1)}Mbps '
      'up=${r.uploadMbps?.toStringAsFixed(1)}Mbps bytes=${r.downloadedBytes}/${r.uploadedBytes} '
      'elapsed=${r.elapsed.inMilliseconds}ms error=${r.error}');
}
