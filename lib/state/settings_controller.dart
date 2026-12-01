import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User preferences and one-time consents, persisted locally.
class SettingsController extends ChangeNotifier {
  SettingsController(this._prefs);
  final SharedPreferences _prefs;

  static const _kTheme = 'theme_mode';
  static const _kScanConsent = 'scan_consent_v1';
  static const _kOnboarded = 'onboarded_v1';
  static const _kRecordUsage = 'record_usage_v1';

  ThemeMode get themeMode => switch (_prefs.getString(_kTheme)) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> setThemeMode(ThemeMode m) async {
    await _prefs.setString(_kTheme, m.name);
    notifyListeners();
  }

  /// The user confirmed they only scan networks they own or may scan.
  bool get scanConsent => _prefs.getBool(_kScanConsent) ?? false;
  Future<void> setScanConsent(bool v) async {
    await _prefs.setBool(_kScanConsent, v);
    notifyListeners();
  }

  bool get onboarded => _prefs.getBool(_kOnboarded) ?? false;
  Future<void> setOnboarded() async {
    await _prefs.setBool(_kOnboarded, true);
    notifyListeners();
  }

  /// Whether the app records its own usage samples while open.
  bool get recordUsage => _prefs.getBool(_kRecordUsage) ?? true;
  Future<void> setRecordUsage(bool v) async {
    await _prefs.setBool(_kRecordUsage, v);
    notifyListeners();
  }

  String? getString(String k) => _prefs.getString(k);
  Future<void> setString(String k, String? v) async {
    if (v == null) {
      await _prefs.remove(k);
    } else {
      await _prefs.setString(k, v);
    }
  }
}
