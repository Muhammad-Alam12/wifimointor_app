import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme.dart';
import '../../services/permission_service.dart';
import '../../state/settings_controller.dart';
import 'privacy_screen.dart';

/// First-run screen: what the app does, what it does not do, and why it asks
/// for location permission (prominent disclosure before the system prompt).
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  bool _busy = false;

  Future<void> _finish({required bool askLocation}) async {
    setState(() => _busy = true);
    if (askLocation) await PermissionService().requestLocation();
    if (!mounted) return;
    await context.read<SettingsController>().setOnboarded();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget point(IconData i, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: t.colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(i, color: t.colorScheme.primary, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(body, style: t.textTheme.bodyMedium),
              ]),
            ),
          ]),
        );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(gradient: AppColors.brandGradient, borderRadius: BorderRadius.circular(20)),
                  child: const Icon(Icons.wifi_rounded, color: Colors.white, size: 40),
                ),
                const SizedBox(height: 20),
                Text('WiFi Monitor', style: t.textTheme.headlineMedium),
                const SizedBox(height: 6),
                Text('Check your connection, test your speed and see what is on your network — honestly.',
                    style: t.textTheme.bodyLarge),
                const SizedBox(height: 28),
                point(Icons.speed_rounded, 'Real speed tests',
                    'Measured with real data transfers to Cloudflare\'s public speed test servers.'),
                point(Icons.devices_other_rounded, 'Device discovery',
                    'Finds devices that answer on your Wi-Fi. Android cannot see every device, and the app tells you when a scan is incomplete.'),
                point(Icons.router_rounded, 'Router monitoring',
                    'Per-device usage is only shown when your router provides it (OpenWrt with Bandwidth Monitor). UPnP routers give totals.'),
                point(Icons.lock_outline_rounded, 'Private by design',
                    'History stays on this phone. No accounts, ads, analytics or tracking. The app never reads other devices\' traffic.'),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(Icons.location_on_outlined, color: t.colorScheme.primary),
                        const SizedBox(width: 8),
                        Text('About location permission', style: t.textTheme.titleSmall),
                      ]),
                      const SizedBox(height: 8),
                      Text(
                        'Android only shows an app the name of your Wi-Fi network (SSID) if the app has location '
                        'permission. WiFi Monitor uses it only to display and label your network. It never reads, '
                        'stores or shares your location.',
                        style: t.textTheme.bodyMedium,
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _finish(askLocation: true),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Allow Wi-Fi name & continue'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: _busy ? null : () => _finish(askLocation: false),
                  child: const Text('Continue without it'),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PrivacyScreen())),
                  child: const Text('Read the privacy policy'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
