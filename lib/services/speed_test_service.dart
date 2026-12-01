import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Where the speed test sends its traffic. The default is Cloudflare's public
/// speed test endpoints (speed.cloudflare.com), which are served from the
/// nearest Cloudflare edge. Any server exposing the same simple interface
/// (GET ?bytes=N, POST body discard, empty-body latency endpoint) can be used.
class SpeedTestServer {
  final String name;
  final Uri Function(int bytes) download;
  final Uri upload;
  final Uri latency;
  final Uri? trace;

  const SpeedTestServer({
    required this.name,
    required this.download,
    required this.upload,
    required this.latency,
    this.trace,
  });

  static SpeedTestServer cloudflare() => SpeedTestServer(
        name: 'Cloudflare',
        download: (b) => Uri.parse('https://speed.cloudflare.com/__down?bytes=$b'),
        upload: Uri.parse('https://speed.cloudflare.com/__up'),
        latency: Uri.parse('https://speed.cloudflare.com/__down?bytes=0'),
        trace: Uri.parse('https://speed.cloudflare.com/cdn-cgi/trace'),
      );
}

enum SpeedPhase { idle, connecting, latency, download, upload, done, cancelled, failed }

class SpeedTestProgress {
  final SpeedPhase phase;
  final double? liveMbps; // instantaneous rate for the gauge (current phase)
  final double? downloadMbps;
  final double? uploadMbps;
  final double? pingMs;
  final double? jitterMs;
  final double progress; // 0..1 overall
  final String? serverLocation;
  final String? error;
  final int downloadedBytes;
  final int uploadedBytes;
  final Duration elapsed;

  const SpeedTestProgress({
    required this.phase,
    this.liveMbps,
    this.downloadMbps,
    this.uploadMbps,
    this.pingMs,
    this.jitterMs,
    this.progress = 0,
    this.serverLocation,
    this.error,
    this.downloadedBytes = 0,
    this.uploadedBytes = 0,
    this.elapsed = Duration.zero,
  });

  static const idle = SpeedTestProgress(phase: SpeedPhase.idle);

  SpeedTestProgress copyWith({
    SpeedPhase? phase,
    double? liveMbps,
    bool clearLive = false,
    double? downloadMbps,
    double? uploadMbps,
    double? pingMs,
    double? jitterMs,
    double? progress,
    String? serverLocation,
    String? error,
    int? downloadedBytes,
    int? uploadedBytes,
    Duration? elapsed,
  }) =>
      SpeedTestProgress(
        phase: phase ?? this.phase,
        liveMbps: clearLive ? null : (liveMbps ?? this.liveMbps),
        downloadMbps: downloadMbps ?? this.downloadMbps,
        uploadMbps: uploadMbps ?? this.uploadMbps,
        pingMs: pingMs ?? this.pingMs,
        jitterMs: jitterMs ?? this.jitterMs,
        progress: progress ?? this.progress,
        serverLocation: serverLocation ?? this.serverLocation,
        error: error ?? this.error,
        downloadedBytes: downloadedBytes ?? this.downloadedBytes,
        uploadedBytes: uploadedBytes ?? this.uploadedBytes,
        elapsed: elapsed ?? this.elapsed,
      );
}

class SpeedTestException implements Exception {
  final String message;
  SpeedTestException(this.message);
  @override
  String toString() => message;
}

class SpeedTestConfig {
  final int latencySamples;
  final Duration downloadDuration;
  final Duration uploadDuration;
  final int downloadStreams;
  final int uploadStreams;
  final Duration connectTimeout;
  final Duration stallTimeout;
  final Duration warmup;

  const SpeedTestConfig({
    this.latencySamples = 16,
    this.downloadDuration = const Duration(seconds: 10),
    this.uploadDuration = const Duration(seconds: 10),
    this.downloadStreams = 4,
    this.uploadStreams = 3,
    this.connectTimeout = const Duration(seconds: 8),
    this.stallTimeout = const Duration(seconds: 8),
    this.warmup = const Duration(milliseconds: 1500),
  });
}

/// Pure statistics used by the speed test (exposed for unit tests).
class SpeedMath {
  SpeedMath._();

  static double mbps(int bytes, Duration d) {
    if (d.inMicroseconds <= 0) return 0;
    return bytes * 8 / d.inMicroseconds; // bits per microsecond == Mbps
  }

  static double median(List<double> v) {
    if (v.isEmpty) return double.nan;
    final s = [...v]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
  }

  /// Mean absolute difference between consecutive latency samples (RFC 3550 style).
  static double jitter(List<double> v) {
    if (v.length < 2) return 0;
    var sum = 0.0;
    for (var i = 1; i < v.length; i++) {
      sum += (v[i] - v[i - 1]).abs();
    }
    return sum / (v.length - 1);
  }

  /// Parses the first `dur=` value of a Server-Timing header (server processing ms).
  static double? serverTimingMs(String? header) {
    if (header == null) return null;
    final m = RegExp(r'dur=([0-9.]+)').firstMatch(header);
    return m == null ? null : double.tryParse(m.group(1)!);
  }

  /// Throughput measured over [samples] (time, cumulative bytes) after the warm-up.
  static double? steadyRate(List<(Duration, int)> samples, Duration warmup) {
    if (samples.length < 2) return null;
    final end = samples.last;
    var start = samples.first;
    for (final s in samples) {
      if (s.$1 >= warmup) {
        start = s;
        break;
      }
    }
    // If the whole test was shorter than the warm-up, fall back to everything.
    if (end.$1 - start.$1 < const Duration(milliseconds: 500)) start = samples.first;
    final bytes = end.$2 - start.$2;
    final dt = end.$1 - start.$1;
    if (dt <= Duration.zero || bytes <= 0) return null;
    return mbps(bytes, dt);
  }

  /// Rate over the trailing [window] of samples, for the live gauge.
  static double? windowRate(List<(Duration, int)> samples, Duration window) {
    if (samples.length < 2) return null;
    final end = samples.last;
    var i = samples.length - 1;
    while (i > 0 && end.$1 - samples[i - 1].$1 <= window) {
      i--;
    }
    if (i == samples.length - 1) i = samples.length - 2;
    final start = samples[i];
    final dt = end.$1 - start.$1;
    if (dt <= Duration.zero) return null;
    return mbps(end.$2 - start.$2, dt);
  }
}

/// Runs a real speed test with HTTP transfers. No values are estimated or
/// simulated: every number comes from bytes actually transferred and timed.
class SpeedTestEngine {
  SpeedTestEngine({SpeedTestServer? server, this.config = const SpeedTestConfig()})
      : server = server ?? SpeedTestServer.cloudflare();

  final SpeedTestServer server;
  final SpeedTestConfig config;

  final _controller = StreamController<SpeedTestProgress>.broadcast();
  Stream<SpeedTestProgress> get progress => _controller.stream;

  bool _cancelled = false;
  final List<HttpClient> _clients = [];
  SpeedTestProgress _state = SpeedTestProgress.idle;
  final Stopwatch _total = Stopwatch();
  static final Uint8List _payload = _makePayload();

  static Uint8List _makePayload() {
    final r = Random();
    final b = Uint8List(256 * 1024);
    for (var i = 0; i < b.length; i++) {
      b[i] = r.nextInt(256);
    }
    return b;
  }

  void _emit(SpeedTestProgress p) {
    _state = p.copyWith(elapsed: _total.elapsed);
    if (!_controller.isClosed) _controller.add(_state);
  }

  HttpClient _newClient() {
    final c = HttpClient()
      ..connectionTimeout = config.connectTimeout
      ..idleTimeout = const Duration(seconds: 5)
      ..userAgent = 'WiFiMonitor/1.0 (Android; speed test)';
    _clients.add(c);
    return c;
  }

  void _closeClients() {
    for (final c in _clients) {
      c.close(force: true);
    }
    _clients.clear();
  }

  /// Stops a running test. Partial results are discarded (not saved as real).
  void cancel() {
    _cancelled = true;
    _closeClients();
  }

  Future<void> dispose() async {
    cancel();
    await _controller.close();
  }

  void _checkCancelled() {
    if (_cancelled) throw const _Cancelled();
  }

  /// Runs latency, download and upload. Returns the final progress state with
  /// phase done, cancelled or failed.
  Future<SpeedTestProgress> run() async {
    _cancelled = false;
    _total
      ..reset()
      ..start();
    _emit(const SpeedTestProgress(phase: SpeedPhase.connecting, progress: 0.01));
    try {
      final location = await _serverLocation();
      _emit(_state.copyWith(phase: SpeedPhase.latency, serverLocation: location, progress: 0.03));
      await _measureLatency();
      _checkCancelled();
      _emit(_state.copyWith(phase: SpeedPhase.download, clearLive: true, progress: 0.15));
      final down = await _measureDownload();
      _checkCancelled();
      _emit(_state.copyWith(phase: SpeedPhase.upload, downloadMbps: down, clearLive: true, progress: 0.57));
      final up = await _measureUpload();
      _checkCancelled();
      _total.stop();
      _emit(_state.copyWith(phase: SpeedPhase.done, uploadMbps: up, clearLive: true, progress: 1));
    } on _Cancelled {
      _total.stop();
      _emit(_state.copyWith(phase: SpeedPhase.cancelled, clearLive: true));
    } on SpeedTestException catch (e) {
      _total.stop();
      _emit(_state.copyWith(phase: SpeedPhase.failed, error: e.message, clearLive: true));
    } on SocketException catch (e) {
      _total.stop();
      _emit(_state.copyWith(
          phase: SpeedPhase.failed, error: _cancelled ? null : 'Network error: ${e.message}', clearLive: true));
      if (_cancelled) _emit(_state.copyWith(phase: SpeedPhase.cancelled));
    } on HttpException catch (e) {
      _total.stop();
      _emit(_state.copyWith(phase: _cancelled ? SpeedPhase.cancelled : SpeedPhase.failed, error: e.message));
    } on TimeoutException {
      _total.stop();
      _emit(_state.copyWith(
          phase: SpeedPhase.failed, error: 'The test server did not respond in time.', clearLive: true));
    } catch (e) {
      _total.stop();
      _emit(_state.copyWith(
          phase: _cancelled ? SpeedPhase.cancelled : SpeedPhase.failed,
          error: _cancelled ? null : 'Unexpected error: $e',
          clearLive: true));
    } finally {
      _closeClients();
    }
    return _state;
  }

  Future<String?> _serverLocation() async {
    final t = server.trace;
    if (t == null) return null;
    final client = _newClient();
    try {
      final req = await client.getUrl(t).timeout(config.connectTimeout);
      final res = await req.close().timeout(config.connectTimeout);
      final body = await res.transform(const SystemEncoding().decoder).join().timeout(config.connectTimeout);
      final map = <String, String>{};
      for (final line in body.split('\n')) {
        final i = line.indexOf('=');
        if (i > 0) map[line.substring(0, i)] = line.substring(i + 1).trim();
      }
      final colo = map['colo'];
      final loc = map['loc'];
      if (colo == null) return null;
      return loc == null ? '${server.name} edge $colo' : '${server.name} edge $colo ($loc)';
    } on SocketException catch (e) {
      throw SpeedTestException(_cancelled ? 'Cancelled' : 'Cannot reach the test server (${e.osError?.message ?? e.message}).');
    } on TimeoutException {
      throw SpeedTestException('The test server is not responding. Check your connection and try again.');
    } on HandshakeException {
      throw SpeedTestException('Secure connection to the test server failed (captive portal or proxy?).');
    }
  }

  /// Latency = TCP handshake time to the test server (SYN -> SYN/ACK), which is
  /// one network round trip with no server processing included.
  Future<void> _measureLatency() async {
    final host = server.latency.host;
    final port = server.latency.hasPort ? server.latency.port : (server.latency.scheme == 'https' ? 443 : 80);
    // Resolve once so DNS time is not counted.
    final addrs = await InternetAddress.lookup(host).timeout(config.connectTimeout);
    if (addrs.isEmpty) throw SpeedTestException('Could not resolve $host.');
    final addr = addrs.first;
    final samples = <double>[];
    var failures = 0;
    for (var i = 0; i <= config.latencySamples; i++) {
      _checkCancelled();
      final sw = Stopwatch()..start();
      try {
        final socket = await Socket.connect(addr, port, timeout: config.connectTimeout);
        final rtt = sw.elapsedMicroseconds / 1000.0;
        socket.destroy();
        if (i == 0) continue; // warm-up
        samples.add(rtt);
      } on SocketException {
        if (++failures > 3) throw SpeedTestException('The test server is not accepting connections.');
        continue;
      }
      _emit(_state.copyWith(
        pingMs: SpeedMath.median(samples),
        jitterMs: SpeedMath.jitter(samples),
        progress: 0.03 + 0.12 * (i / config.latencySamples),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    if (samples.isEmpty) throw SpeedTestException('Could not measure latency to the test server.');
  }

  Future<double> _measureDownload() async {
    final samples = <(Duration, int)>[(Duration.zero, 0)];
    var total = 0;
    final sw = Stopwatch()..start();
    var lastByteAt = Duration.zero;
    final deadline = config.downloadDuration;
    final workers = <Future<void>>[];
    Object? workerError;
    var active = 0;

    Future<void> worker() async {
      active++;
      final client = _newClient();
      var size = 1000000;
      while (!_cancelled && sw.elapsed < deadline) {
        try {
          final req = await client.getUrl(server.download(size)).timeout(config.connectTimeout);
          final res = await req.close().timeout(config.connectTimeout);
          if (res.statusCode != 200) {
            throw SpeedTestException('Download server returned HTTP ${res.statusCode}.');
          }
          await for (final chunk in res) {
            total += chunk.length;
            lastByteAt = sw.elapsed;
            if (_cancelled || sw.elapsed >= deadline) break;
          }
        } catch (e) {
          if (_cancelled || sw.elapsed >= deadline) break;
          workerError ??= e;
          break;
        }
        // Grow request size so fast links are not dominated by request overhead.
        if (size < 50000000) size *= 4;
      }
      active--;
    }

    for (var i = 0; i < config.downloadStreams; i++) {
      workers.add(worker());
    }
    await _sample(sw, deadline, () => total, samples, lastByteAt: () => lastByteAt,
        workersDone: () => active == 0, workerError: () => workerError,
        progressFrom: 0.15, progressTo: 0.57, onLive: (mbps) {
      _emit(_state.copyWith(liveMbps: mbps, downloadedBytes: total));
    });
    _closeClientsAfterPhase();
    await Future.wait(workers).timeout(const Duration(seconds: 3), onTimeout: () => []);
    _checkCancelled();
    final rate = SpeedMath.steadyRate(samples, config.warmup);
    if (rate == null || total == 0) {
      if (workerError != null) throw SpeedTestException('Download failed: ${_describe(workerError!)}');
      throw SpeedTestException('No data was received from the test server.');
    }
    _emit(_state.copyWith(downloadedBytes: total));
    return rate;
  }

  Future<double> _measureUpload() async {
    final samples = <(Duration, int)>[(Duration.zero, 0)];
    var total = 0;
    final sw = Stopwatch()..start();
    var lastByteAt = Duration.zero;
    final deadline = config.uploadDuration;
    final workers = <Future<void>>[];
    Object? workerError;
    var active = 0;

    Future<void> worker() async {
      active++;
      final client = _newClient();
      var size = 256 * 1024;
      while (!_cancelled && sw.elapsed < deadline) {
        try {
          final req = await client.postUrl(server.upload).timeout(config.connectTimeout);
          req.contentLength = size;
          req.headers.contentType = ContentType.binary;
          var sent = 0;
          while (sent < size) {
            final n = min(_payload.length, size - sent);
            req.add(n == _payload.length ? _payload : Uint8List.sublistView(_payload, 0, n));
            await req.flush().timeout(config.stallTimeout);
            sent += n;
            total += n;
            lastByteAt = sw.elapsed;
            if (_cancelled || sw.elapsed >= deadline) break;
          }
          if (sent < size) {
            // Abandon the unfinished request; bytes already flushed were sent.
            req.abort();
            break;
          }
          final res = await req.close().timeout(config.stallTimeout);
          await res.drain<void>();
          if (res.statusCode >= 400) {
            throw SpeedTestException('Upload server returned HTTP ${res.statusCode}.');
          }
        } catch (e) {
          if (_cancelled || sw.elapsed >= deadline) break;
          workerError ??= e;
          break;
        }
        if (size < 16 * 1024 * 1024) size *= 4;
      }
      active--;
    }

    for (var i = 0; i < config.uploadStreams; i++) {
      workers.add(worker());
    }
    await _sample(sw, deadline, () => total, samples, lastByteAt: () => lastByteAt,
        workersDone: () => active == 0, workerError: () => workerError,
        progressFrom: 0.57, progressTo: 0.99, onLive: (mbps) {
      _emit(_state.copyWith(liveMbps: mbps, uploadedBytes: total));
    });
    _closeClientsAfterPhase();
    await Future.wait(workers).timeout(const Duration(seconds: 3), onTimeout: () => []);
    _checkCancelled();
    final rate = SpeedMath.steadyRate(samples, config.warmup);
    if (rate == null || total == 0) {
      if (workerError != null) throw SpeedTestException('Upload failed: ${_describe(workerError!)}');
      throw SpeedTestException('The upload could not be completed.');
    }
    _emit(_state.copyWith(uploadedBytes: total));
    return rate;
  }

  void _closeClientsAfterPhase() => _closeClients();

  Future<void> _sample(
    Stopwatch sw,
    Duration deadline,
    int Function() bytes,
    List<(Duration, int)> samples, {
    required Duration Function() lastByteAt,
    required bool Function() workersDone,
    required Object? Function() workerError,
    required double progressFrom,
    required double progressTo,
    required void Function(double mbps) onLive,
  }) async {
    while (!_cancelled && sw.elapsed < deadline) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      samples.add((sw.elapsed, bytes()));
      final live = SpeedMath.windowRate(samples, const Duration(milliseconds: 1500));
      final frac = (sw.elapsed.inMilliseconds / deadline.inMilliseconds).clamp(0.0, 1.0);
      _state = _state.copyWith(progress: progressFrom + (progressTo - progressFrom) * frac);
      if (live != null) onLive(live);
      // Every stream ended early (usually an error): stop waiting.
      if (workersDone()) break;
      // Abort when nothing has moved for too long (dead or captive network).
      if (sw.elapsed - lastByteAt() > config.stallTimeout) {
        final err = workerError();
        if (bytes() == 0 && err != null) throw SpeedTestException(_describe(err));
        if (bytes() == 0) {
          throw SpeedTestException('The connection stalled: no data moved for '
              '${config.stallTimeout.inSeconds} seconds.');
        }
        break;
      }
    }
    _checkCancelled();
  }

  String _describe(Object e) {
    if (e is SocketException) return e.osError?.message ?? e.message;
    if (e is TimeoutException) return 'timed out';
    if (e is SpeedTestException) return e.message;
    return e.toString();
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
