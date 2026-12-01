import 'package:permission_handler/permission_handler.dart';

enum LocationAccess { granted, denied, permanentlyDenied }

/// Location permission is requested only because Android hides the Wi-Fi
/// name (SSID) and access-point BSSID from apps without it.
class PermissionService {
  Future<LocationAccess> locationStatus() async {
    final s = await Permission.locationWhenInUse.status;
    return _map(s);
  }

  Future<LocationAccess> requestLocation() async {
    final s = await Permission.locationWhenInUse.request();
    return _map(s);
  }

  Future<bool> openSettings() => openAppSettings();

  LocationAccess _map(PermissionStatus s) {
    if (s.isGranted || s.isLimited) return LocationAccess.granted;
    if (s.isPermanentlyDenied || s.isRestricted) return LocationAccess.permanentlyDenied;
    return LocationAccess.denied;
  }
}
