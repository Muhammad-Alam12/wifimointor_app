import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/theme.dart';
import 'data/db/app_database.dart';
import 'data/repositories/repositories.dart';
import 'services/native_bridge.dart';
import 'services/network_scanner.dart';
import 'services/oui_lookup.dart';
import 'services/permission_service.dart';
import 'state/network_controller.dart';
import 'state/router_controller.dart';
import 'state/scanner_controller.dart';
import 'state/settings_controller.dart';
import 'state/speed_test_controller.dart';
import 'state/usage_controller.dart';
import 'ui/app_shell.dart';
import 'ui/screens/onboarding_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent));

  final prefs = await SharedPreferences.getInstance();
  final db = await AppDatabase.open();
  OuiLookup? oui;
  try {
    oui = await OuiLookup.load();
  } catch (_) {
    oui = null; // Manufacturer names will simply be unavailable.
  }

  final platform = NativeBridge();
  final settings = SettingsController(prefs);
  final usageRepo = UsageRepository(db);
  final deviceRepo = DeviceRepository(db);
  final routerUsageRepo = RouterUsageRepository(db);
  final speedRepo = SpeedTestRepository(db);
  unawaited(usageRepo.prune());
  unawaited(routerUsageRepo.prune());

  final network = NetworkController(platform, PermissionService(), usageRepo, settings);

  runApp(MultiProvider(
    providers: [
      Provider<NetworkPlatform>.value(value: platform),
      ChangeNotifierProvider.value(value: settings),
      ChangeNotifierProvider.value(value: network),
      ChangeNotifierProvider(create: (_) => SpeedTestController(speedRepo, network)..loadHistory()),
      ChangeNotifierProvider(create: (_) => ScannerController(NetworkScanner(platform, oui), deviceRepo, network)),
      ChangeNotifierProvider(create: (_) => UsageController(platform, usageRepo)),
      ChangeNotifierProvider(
          create: (_) => RouterController(settings, network, deviceRepo, routerUsageRepo, oui)..init()),
    ],
    child: const WifiMonitorApp(),
  ));
}

class WifiMonitorApp extends StatelessWidget {
  const WifiMonitorApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    return MaterialApp(
      title: 'WiFi Monitor',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      home: settings.onboarded ? const AppShell() : const OnboardingScreen(),
    );
  }
}
