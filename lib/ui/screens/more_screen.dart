import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/native_bridge.dart';
import '../../services/permission_service.dart';
import '../../state/network_controller.dart';
import '../../state/router_controller.dart';
import '../../state/scanner_controller.dart';
import '../../state/settings_controller.dart';
import '../../state/speed_test_controller.dart';
import '../../state/usage_controller.dart';
import '../widgets/common.dart';
import 'network_info_screen.dart';
import 'privacy_screen.dart';
import 'router_screen.dart';
import 'signal_screen.dart';
import 'speed_test_screen.dart' show confirmDialog;

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>();
    final net = context.watch<NetworkController>();
    final platform = context.read<NetworkPlatform>();
    void go(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    Widget tile(IconData i, Color c, String title, String sub, VoidCallback onTap) => ListTile(
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Icon(i, color: c),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(sub),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        );
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: PageBody(children: [
        Card(
          child: Column(children: [
            tile(Icons.show_chart_rounded, AppColors.ping, 'Live signal monitor', 'dBm, quality and live graph',
                () => go(const SignalScreen())),
            tile(Icons.shield_outlined, AppColors.teal, 'Network & security', 'Security type, DNS, addresses, tips',
                () => go(const NetworkInfoScreen())),
            tile(Icons.router_rounded, AppColors.brand, 'Router monitoring', 'Devices and per-device usage from your router',
                () => go(const RouterScreen())),
          ]),
        ),
        SectionCard(
          title: 'Appearance',
          icon: Icons.palette_outlined,
          child: SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.brightness_auto_rounded)),
              ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode_rounded)),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode_rounded)),
            ],
            selected: {settings.themeMode},
            onSelectionChanged: (s) => settings.setThemeMode(s.first),
          ),
        ),
        SectionCard(
          title: 'Permissions',
          icon: Icons.verified_user_outlined,
          child: Column(children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Location (Wi-Fi name only)'),
              subtitle: Text(switch (net.locationAccess) {
                LocationAccess.granted => 'Allowed',
                LocationAccess.permanentlyDenied => 'Denied — change in system settings',
                _ => 'Not allowed — Wi-Fi name is hidden',
              }),
              trailing: net.locationAccess == LocationAccess.granted
                  ? const Icon(Icons.check_circle_rounded, color: AppColors.download)
                  : TextButton(
                      onPressed: () async {
                        if (net.locationAccess == LocationAccess.permanentlyDenied) {
                          await platform.openAppSettings();
                        } else {
                          await net.requestLocation();
                        }
                      },
                      child: const Text('Allow'),
                    ),
            ),
            FutureBuilder<bool>(
              future: platform.hasUsageAccess(),
              builder: (context, s) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Usage access (data usage history)'),
                subtitle: Text(s.data == true ? 'Granted' : 'Not granted — optional'),
                trailing: s.data == true
                    ? const Icon(Icons.check_circle_rounded, color: AppColors.download)
                    : TextButton(onPressed: platform.openUsageAccessSettings, child: const Text('Open')),
              ),
            ),
          ]),
        ),
        SectionCard(
          title: 'Data',
          icon: Icons.storage_rounded,
          child: Column(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Record usage while the app is open'),
              subtitle: const Text('Saves this phone\'s traffic with the network name, once a minute'),
              value: settings.recordUsage,
              onChanged: settings.setRecordUsage,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.delete_forever_outlined, color: AppColors.danger),
              title: const Text('Delete all app data'),
              subtitle: const Text('Speed tests, devices, history and router readings'),
              onTap: () async {
                if (!await confirmDialog(context, 'Delete all data?', 'Everything stored by WiFi Monitor on this phone will be deleted.')) {
                  return;
                }
                if (!context.mounted) return;
                await context.read<SpeedTestController>().clearHistory();
                if (!context.mounted) return;
                await context.read<ScannerController>().clearHistory();
                if (!context.mounted) return;
                await context.read<UsageController>().clearHistory();
                if (!context.mounted) return;
                final r = context.read<RouterController>();
                await r.clearHistory();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('All data deleted')));
                }
              },
            ),
          ]),
        ),
        Card(
          child: Column(children: [
            tile(Icons.privacy_tip_outlined, AppColors.teal, 'Privacy policy', 'What the app collects and why',
                () => go(const PrivacyScreen())),
            tile(Icons.info_outline_rounded, AppColors.brand, 'About & limitations', 'What works on which phones and routers',
                () => go(const AboutScreen())),
          ]),
        ),
      ]),
    );
  }
}
