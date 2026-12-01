import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/models/models.dart';
import 'common.dart';

/// Picks an icon from what the device itself reported (name, UPnP model,
/// manufacturer, open ports). Purely cosmetic.
IconData deviceIcon(NetworkDevice d) {
  if (d.sources.contains(DiscoverySource.self)) return Icons.smartphone_rounded;
  if (d.sources.contains(DiscoverySource.gateway)) return Icons.router_rounded;
  final s = '${d.customName ?? ''} ${d.hostname ?? ''} ${d.model ?? ''} ${d.vendor ?? ''}'.toLowerCase();
  bool has(List<String> k) => k.any(s.contains);
  if (has(['tv', 'bravia', 'roku', 'chromecast', 'fire', 'shield', 'webos', 'tizen'])) return Icons.tv_rounded;
  if (has(['printer', 'epson', 'canon', 'brother', 'hp ', 'laserjet']) || d.openPorts.contains(9100)) {
    return Icons.print_rounded;
  }
  if (has(['iphone', 'android', 'pixel', 'galaxy', 'phone', 'oneplus', 'xiaomi', 'redmi'])) {
    return Icons.smartphone_rounded;
  }
  if (has(['ipad', 'tab'])) return Icons.tablet_android_rounded;
  if (has(['macbook', 'laptop', 'desktop', 'pc', 'windows', 'imac', 'thinkpad'])) return Icons.laptop_rounded;
  if (has(['echo', 'sonos', 'speaker', 'homepod', 'nest', 'google home'])) return Icons.speaker_rounded;
  if (has(['camera', 'cam', 'ring', 'hikvision', 'dahua']) || d.openPorts.contains(554)) return Icons.videocam_rounded;
  if (has(['playstation', 'xbox', 'nintendo', 'switch'])) return Icons.sports_esports_rounded;
  if (has(['router', 'gateway', 'access point', 'mesh', 'tp-link', 'netgear', 'asus', 'eero', 'ubiquiti'])) {
    return Icons.router_outlined;
  }
  if (d.openPorts.contains(62078)) return Icons.phone_iphone_rounded;
  if (d.openPorts.contains(445) || d.openPorts.contains(22)) return Icons.computer_rounded;
  return Icons.devices_other_rounded;
}

class DeviceTile extends StatelessWidget {
  const DeviceTile({super.key, required this.device, this.onTap, this.trailing});
  final NetworkDevice device;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final d = device;
    final color = d.online ? t.colorScheme.primary : t.disabledColor;
    final sub = [d.ip, if (d.vendor != null && d.hostname != null) d.vendor!].join(' · ');
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Stack(clipBehavior: Clip.none, children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
          child: Icon(deviceIcon(d), color: color),
        ),
        Positioned(
          right: -2,
          bottom: -2,
          child: Container(
            width: 13,
            height: 13,
            decoration: BoxDecoration(
              color: d.online ? AppColors.download : Colors.grey,
              shape: BoxShape.circle,
              border: Border.all(color: t.cardTheme.color ?? t.colorScheme.surface, width: 2),
            ),
          ),
        ),
      ]),
      title: Row(children: [
        Flexible(child: Text(d.displayName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
        if (d.isNew) ...[const SizedBox(width: 6), const StatusPill('NEW', color: AppColors.ping)],
      ]),
      subtitle: Text(d.online ? sub : '$sub · last seen ${Fmt.relative(d.lastSeen)}',
          maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
    );
  }
}
