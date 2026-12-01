import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:wifi_monitor/core/theme.dart';
import 'package:wifi_monitor/data/db/app_database.dart';
import 'package:wifi_monitor/data/repositories/repositories.dart';
import 'package:wifi_monitor/services/native_bridge.dart';
import 'package:wifi_monitor/services/permission_service.dart';
import 'package:wifi_monitor/state/network_controller.dart';
import 'package:wifi_monitor/state/settings_controller.dart';
import 'package:wifi_monitor/ui/screens/dashboard_screen.dart';
import 'package:wifi_monitor/ui/screens/network_info_screen.dart';
import 'package:wifi_monitor/ui/widgets/common.dart';
import 'package:wifi_monitor/ui/widgets/speedometer.dart';

import 'fakes.dart';

void main() {
  late AppDatabase db;
  late SettingsController settings;

  setUpAll(() async {
    sqfliteFfiInit();
    db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    SharedPreferences.setMockInitialValues({});
    settings = SettingsController(await SharedPreferences.getInstance());
  });

  Future<NetworkController> pump(WidgetTester tester, FakePlatform p,
      {LocationAccess access = LocationAccess.granted, ThemeData? theme}) async {
    final c = NetworkController(p, FakePermissions(access), UsageRepository(db), settings);
    await tester.runAsync(c.refresh);
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<NetworkPlatform>.value(value: p),
        ChangeNotifierProvider.value(value: c),
      ],
      child: MaterialApp(theme: theme ?? AppTheme.light(), home: DashboardScreen(onNavigate: (_) {})),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    return c;
  }

  testWidgets('dashboard: Wi-Fi connected shows SSID, signal, IP and gateway', (tester) async {
    await pump(tester, FakePlatform());
    expect(find.text('HomeNet'), findsOneWidget);
    expect(find.text('-58 dBm'), findsWidgets);
    expect(find.text('Internet OK'), findsOneWidget);
    expect(find.text('5 GHz'), findsWidgets);
    await tester.scrollUntilVisible(find.text('192.168.1.1'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('192.168.1.23'), findsOneWidget);
  });

  testWidgets('dashboard: weak signal is labelled Weak', (tester) async {
    await pump(tester, FakePlatform(info: FakePlatform.wifiInfo(rssi: -82)));
    expect(find.text('Weak'), findsOneWidget);
  });

  testWidgets('dashboard: disconnected state', (tester) async {
    await pump(tester, FakePlatform(info: FakePlatform.offlineInfo()));
    expect(find.text('Not connected'), findsWidgets);
    expect(find.text('Offline'), findsWidgets);
  });

  testWidgets('dashboard: mobile data shows connection type and no Wi-Fi card', (tester) async {
    await pump(tester, FakePlatform(info: FakePlatform.mobileInfo()), theme: AppTheme.dark());
    expect(find.text('Mobile data'), findsWidgets);
    expect(find.text('Wi-Fi link'), findsNothing);
  });

  testWidgets('dashboard: permission denied explains hidden SSID', (tester) async {
    await pump(tester, FakePlatform(info: FakePlatform.wifiInfo(ssid: null)), access: LocationAccess.denied);
    expect(find.text('Wi-Fi (name hidden)'), findsOneWidget);
    expect(find.textContaining('location permission'), findsOneWidget);
    expect(find.text('Allow'), findsOneWidget);
  });

  testWidgets('network info shows security type and a non-audit disclaimer', (tester) async {
    final p = FakePlatform();
    final c = NetworkController(p, FakePermissions(), UsageRepository(db), settings);
    await tester.runAsync(c.refresh);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: c,
      child: MaterialApp(theme: AppTheme.light(), home: const NetworkInfoScreen()),
    ));
    await tester.pump();
    expect(find.text('WPA3-Personal (SAE)'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('cannot audit'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('cannot audit'), findsOneWidget);
  });

  testWidgets('speedometer shows a dash when idle and a value when measuring', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: const Scaffold(body: Speedometer(value: null, color: AppColors.download, label: 'Ready')),
    ));
    expect(find.text('—'), findsOneWidget);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: const Scaffold(body: Speedometer(value: 87.4, color: AppColors.download, label: 'Downloading')),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('87.4'), findsOneWidget);
    expect(Speedometer.fraction(0), 0);
    expect(Speedometer.fraction(1000), 1);
    expect(Speedometer.fraction(50), closeTo(4 / 8, 1e-9));
  });

  testWidgets('empty and error states render', (tester) async {
    var retried = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          const EmptyState(icon: Icons.devices, title: 'No devices responded'),
          ErrorBanner('Network error', onRetry: () => retried = true),
        ]),
      ),
    ));
    expect(find.text('No devices responded'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);
  });
}
