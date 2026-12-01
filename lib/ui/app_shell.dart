import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../state/network_controller.dart';
import 'screens/dashboard_screen.dart';
import 'screens/devices_screen.dart';
import 'screens/more_screen.dart';
import 'screens/speed_test_screen.dart';
import 'screens/usage_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  final _visited = <int>{0};
  late final NetworkController _network;

  static const _dest = [
    (Icons.wifi_rounded, Icons.wifi_outlined, 'Home'),
    (Icons.speed_rounded, Icons.speed_outlined, 'Speed'),
    (Icons.devices_rounded, Icons.devices_outlined, 'Devices'),
    (Icons.insert_chart_rounded, Icons.insert_chart_outlined, 'Usage'),
    (Icons.grid_view_rounded, Icons.grid_view_outlined, 'More'),
  ];

  @override
  void initState() {
    super.initState();
    _network = context.read<NetworkController>();
    _network.init();
    _network.attachLive(); // dashboard is the first tab
  }

  void _select(int i) {
    if (i == _index) return;
    if (_index == 0) _network.detachLive();
    if (i == 0) _network.attachLive();
    setState(() {
      _index = i;
      _visited.add(i);
    });
  }

  @override
  void dispose() {
    if (_index == 0) _network.detachLive();
    super.dispose();
  }

  Widget _page(int i) {
    // Build tabs lazily on first visit, then keep their state.
    if (!_visited.contains(i)) return const SizedBox.shrink();
    return switch (i) {
      0 => DashboardScreen(onNavigate: _select),
      1 => const SpeedTestScreen(),
      2 => const DevicesScreen(),
      3 => const UsageScreen(),
      _ => const MoreScreen(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final body = IndexedStack(index: _index, children: List.generate(_dest.length, _page));
    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: _index,
            onDestinationSelected: _select,
            labelType: NavigationRailLabelType.all,
            destinations: [
              for (final d in _dest)
                NavigationRailDestination(icon: Icon(d.$2), selectedIcon: Icon(d.$1), label: Text(d.$3)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _select,
        destinations: [
          for (final d in _dest) NavigationDestination(icon: Icon(d.$2), selectedIcon: Icon(d.$1), label: d.$3),
        ],
      ),
    );
  }
}
