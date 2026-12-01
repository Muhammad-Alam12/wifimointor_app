import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_monitor/services/speed_test_service.dart';

/// A real local HTTP server implementing the speed test protocol, so the
/// engine is exercised with genuine socket transfers (no mocked numbers).
class LocalSpeedServer {
  late HttpServer server;
  int uploadedBytes = 0;
  int downloadStatus = 200;
  bool stallDownload = false;
  Duration latencyDelay = const Duration(milliseconds: 5);

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle);
  }

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');

  SpeedTestServer get config => SpeedTestServer(
        name: 'Local',
        download: (b) => base.replace(path: '/down', queryParameters: {'bytes': '$b'}),
        upload: base.replace(path: '/up'),
        latency: base.replace(path: '/ping'),
        trace: base.replace(path: '/trace'),
      );

  Future<void> _handle(HttpRequest req) async {
    switch (req.uri.path) {
      case '/trace':
        req.response.write('fl=1\ncolo=TST\nloc=PK\n');
        await req.response.close();
      case '/ping':
        await Future<void>.delayed(latencyDelay);
        req.response.headers.set('server-timing', 'cfRequestDuration;dur=1');
        await req.response.close();
      case '/down':
        if (downloadStatus != 200) {
          req.response.statusCode = downloadStatus;
          await req.response.close();
          return;
        }
        if (stallDownload) {
          await Future<void>.delayed(const Duration(seconds: 30));
          return;
        }
        final n = int.parse(req.uri.queryParameters['bytes'] ?? '0');
        req.response.contentLength = n;
        final chunk = Uint8List(64 * 1024);
        var sent = 0;
        try {
          while (sent < n) {
            final m = (n - sent) < chunk.length ? n - sent : chunk.length;
            req.response.add(m == chunk.length ? chunk : Uint8List.sublistView(chunk, 0, m));
            sent += m;
            await req.response.flush();
          }
          await req.response.close();
        } catch (_) {}
      case '/up':
        try {
          await for (final c in req) {
            uploadedBytes += c.length;
          }
          await req.response.close();
        } catch (_) {}
      default:
        req.response.statusCode = 404;
        await req.response.close();
    }
  }

  Future<void> stop() => server.close(force: true);
}

void main() {
  const fast = SpeedTestConfig(
    latencySamples: 5,
    downloadDuration: Duration(seconds: 2),
    uploadDuration: Duration(seconds: 2),
    downloadStreams: 2,
    uploadStreams: 2,
    connectTimeout: Duration(seconds: 2),
    stallTimeout: Duration(seconds: 2),
    warmup: Duration(milliseconds: 300),
  );

  group('SpeedMath', () {
    test('mbps from bytes and duration', () {
      expect(SpeedMath.mbps(12500000, const Duration(seconds: 1)), closeTo(100, 1e-9));
      expect(SpeedMath.mbps(10, Duration.zero), 0);
    });
    test('median and jitter', () {
      expect(SpeedMath.median([5, 1, 3]), 3);
      expect(SpeedMath.median([4, 1, 3, 2]), 2.5);
      expect(SpeedMath.jitter([10, 12, 11, 15]), closeTo((2 + 1 + 4) / 3, 1e-9));
      expect(SpeedMath.jitter([10]), 0);
    });
    test('server timing header', () {
      expect(SpeedMath.serverTimingMs('cfRequestDuration;dur=12.5'), 12.5);
      expect(SpeedMath.serverTimingMs(null), isNull);
    });
    test('steady rate skips warm-up', () {
      final s = <(Duration, int)>[
        (Duration.zero, 0),
        (const Duration(seconds: 1), 100), // slow start
        (const Duration(seconds: 2), 1250100),
        (const Duration(seconds: 3), 2500100),
      ];
      expect(SpeedMath.steadyRate(s, const Duration(seconds: 1)), closeTo(10, 1e-6));
    });
  });

  group('SpeedTestEngine against a local server', () {
    late LocalSpeedServer srv;
    setUp(() async {
      srv = LocalSpeedServer();
      await srv.start();
    });
    tearDown(() => srv.stop());

    test('measures real download, upload, ping and jitter', () async {
      final e = SpeedTestEngine(server: srv.config, config: fast);
      final phases = <SpeedPhase>{};
      final sub = e.progress.listen((p) => phases.add(p.phase));
      final r = await e.run();
      await Future<void>.delayed(Duration.zero); // let the last broadcast event arrive
      await sub.cancel();
      await e.dispose();
      expect(r.phase, SpeedPhase.done, reason: r.error);
      expect(r.downloadMbps, greaterThan(0));
      expect(r.uploadMbps, greaterThan(0));
      expect(r.pingMs, isNotNull);
      expect(r.jitterMs, isNotNull);
      expect(r.serverLocation, 'Local edge TST (PK)');
      expect(r.downloadedBytes, greaterThan(0));
      expect(srv.uploadedBytes, greaterThan(0));
      expect(phases, containsAll([SpeedPhase.latency, SpeedPhase.download, SpeedPhase.upload, SpeedPhase.done]));
      // Reported speed is consistent with bytes actually moved.
      final maxPossible = r.downloadedBytes * 8 / 1e6 / 0.2; // bytes over at least 0.2 s of steady window
      expect(r.downloadMbps!, lessThan(maxPossible));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('reports failure when server returns an error', () async {
      srv.downloadStatus = 503;
      final e = SpeedTestEngine(server: srv.config, config: fast);
      final r = await e.run();
      await e.dispose();
      expect(r.phase, SpeedPhase.failed);
      expect(r.error, contains('503'));
      expect(r.downloadMbps, isNull);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('stalled server fails instead of showing a value', () async {
      srv.stallDownload = true;
      final e = SpeedTestEngine(server: srv.config, config: fast);
      final r = await e.run();
      await e.dispose();
      expect(r.phase, SpeedPhase.failed);
      expect(r.downloadMbps, isNull);
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('cancel stops the test and returns cancelled', () async {
      final e = SpeedTestEngine(server: srv.config, config: fast);
      final done = e.run();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      e.cancel();
      final r = await done;
      await e.dispose();
      expect(r.phase, SpeedPhase.cancelled);
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  test('unreachable server fails with a clear message', () async {
    // Bind then close a port so nothing listens on it.
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s.port;
    await s.close();
    final base = Uri.parse('http://127.0.0.1:$port');
    final e = SpeedTestEngine(
      server: SpeedTestServer(
        name: 'Dead',
        download: (b) => base,
        upload: base,
        latency: base,
        trace: base,
      ),
      config: fast,
    );
    final r = await e.run();
    await e.dispose();
    expect(r.phase, SpeedPhase.failed);
    expect(r.error, contains('Cannot reach'));
  }, timeout: const Timeout(Duration(seconds: 30)));
}
