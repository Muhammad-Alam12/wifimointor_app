/// Pure helpers for interpreting Wi-Fi radio values reported by Android.
enum SignalLevel { excellent, good, fair, weak }

class SignalMath {
  SignalMath._();

  /// Maps RSSI (dBm) to a 0-100 quality percentage using the common linear
  /// scale where -100 dBm = 0 % and -50 dBm (or better) = 100 %.
  static int qualityPercent(int rssi) {
    final q = 2 * (rssi + 100);
    if (q < 0) return 0;
    if (q > 100) return 100;
    return q;
  }

  static SignalLevel level(int rssi) {
    if (rssi >= -55) return SignalLevel.excellent;
    if (rssi >= -67) return SignalLevel.good;
    if (rssi >= -75) return SignalLevel.fair;
    return SignalLevel.weak;
  }

  static String levelLabel(SignalLevel l) => switch (l) {
        SignalLevel.excellent => 'Excellent',
        SignalLevel.good => 'Good',
        SignalLevel.fair => 'Fair',
        SignalLevel.weak => 'Weak',
      };

  /// Number of filled bars (1-4) for an icon.
  static int bars(int rssi) => switch (level(rssi)) {
        SignalLevel.excellent => 4,
        SignalLevel.good => 3,
        SignalLevel.fair => 2,
        SignalLevel.weak => 1,
      };

  static String? band(int? frequencyMhz) {
    final f = frequencyMhz;
    if (f == null || f <= 0) return null;
    if (f >= 2400 && f < 2500) return '2.4 GHz';
    if (f >= 4900 && f < 5925) return '5 GHz';
    if (f >= 5925 && f <= 7125) return '6 GHz';
    if (f >= 57000 && f <= 71000) return '60 GHz';
    return null;
  }

  static int? channel(int? frequencyMhz) {
    final f = frequencyMhz;
    if (f == null || f <= 0) return null;
    if (f == 2484) return 14;
    if (f >= 2412 && f < 2484) return (f - 2407) ~/ 5;
    if (f >= 5925 && f <= 7125) {
      if (f == 5935) return 2;
      return (f - 5950) ~/ 5;
    }
    if (f >= 4900 && f < 5925) return (f - 5000) ~/ 5;
    return null;
  }
}
