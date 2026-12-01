import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Looks up the manufacturer registered for a MAC address prefix (IEEE OUI),
/// from a bundled copy of the Wireshark manufacturer database.
///
/// Randomised / locally administered MACs (used by most phones for privacy)
/// carry no manufacturer, so they return null rather than a guess.
class OuiLookup {
  OuiLookup._(this._table);
  final Map<String, String> _table;

  static OuiLookup? _instance;

  static Future<OuiLookup> load({AssetBundle? bundle}) async {
    if (_instance != null) return _instance!;
    final data = await (bundle ?? rootBundle).load('assets/oui.tsv.gz');
    final text = utf8.decode(gzip.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes)));
    _instance = OuiLookup._(parse(text));
    return _instance!;
  }

  static Map<String, String> parse(String text) {
    final m = <String, String>{};
    for (final line in const LineSplitter().convert(text)) {
      final i = line.indexOf('\t');
      if (i == 6) m[line.substring(0, 6)] = line.substring(7);
    }
    return m;
  }

  factory OuiLookup.fromTable(Map<String, String> table) => OuiLookup._(table);

  static String? normalize(String? mac) {
    if (mac == null) return null;
    final hex = mac.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
    return hex.length == 12 ? hex : null;
  }

  /// True when the second-least-significant bit of the first octet is set,
  /// i.e. a randomised or otherwise locally assigned address.
  static bool isLocallyAdministered(String mac) {
    final n = normalize(mac);
    if (n == null) return false;
    return (int.parse(n.substring(0, 2), radix: 16) & 0x02) != 0;
  }

  String? vendorFor(String? mac) {
    final n = normalize(mac);
    if (n == null || isLocallyAdministered(n)) return null;
    return _table[n.substring(0, 6)];
  }
}
