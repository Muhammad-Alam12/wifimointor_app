import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:xml/xml.dart';

/// A response to an SSDP M-SEARCH (UPnP discovery).
class SsdpResponse {
  final InternetAddress from;
  final String? location;
  final String? server;
  final String? st;
  final String? usn;
  const SsdpResponse({required this.from, this.location, this.server, this.st, this.usn});

  static SsdpResponse? parse(String text, InternetAddress from) {
    final lines = const LineSplitter().convert(text);
    if (lines.isEmpty || !lines.first.toUpperCase().startsWith('HTTP/1.1 200')) {
      // NOTIFY announcements are also accepted.
      if (lines.isEmpty || !lines.first.toUpperCase().startsWith('NOTIFY')) return null;
    }
    final h = <String, String>{};
    for (final l in lines.skip(1)) {
      final i = l.indexOf(':');
      if (i > 0) h[l.substring(0, i).trim().toUpperCase()] = l.substring(i + 1).trim();
    }
    return SsdpResponse(
      from: from,
      location: h['LOCATION'],
      server: h['SERVER'],
      st: h['ST'] ?? h['NT'],
      usn: h['USN'],
    );
  }
}

/// Parsed UPnP device description (the XML at an SSDP LOCATION).
class UpnpDescription {
  final String? friendlyName;
  final String? manufacturer;
  final String? modelName;
  final String? modelNumber;
  final String? deviceType;
  final Map<String, Uri> controlUrls; // serviceType -> absolute control URL

  const UpnpDescription({
    this.friendlyName,
    this.manufacturer,
    this.modelName,
    this.modelNumber,
    this.deviceType,
    this.controlUrls = const {},
  });

  bool get isInternetGateway => (deviceType ?? '').contains('InternetGatewayDevice');

  Uri? get wanCommonInterfaceConfig {
    for (final e in controlUrls.entries) {
      if (e.key.contains('WANCommonInterfaceConfig')) return e.value;
    }
    return null;
  }

  String? get wanCommonServiceType {
    for (final k in controlUrls.keys) {
      if (k.contains('WANCommonInterfaceConfig')) return k;
    }
    return null;
  }

  static UpnpDescription parse(String xmlText, Uri base) {
    final doc = XmlDocument.parse(xmlText);
    String? first(XmlElement root, String name) {
      final it = root.findAllElements(name);
      return it.isEmpty ? null : it.first.innerText.trim();
    }

    final devices = doc.findAllElements('device');
    final root = devices.isEmpty ? doc.rootElement : devices.first;
    final urlBaseText = first(doc.rootElement, 'URLBase');
    final effectiveBase = (urlBaseText != null && urlBaseText.isNotEmpty) ? Uri.parse(urlBaseText) : base;
    final controls = <String, Uri>{};
    for (final s in doc.findAllElements('service')) {
      final type = first(s, 'serviceType');
      final ctl = first(s, 'controlURL');
      if (type != null && ctl != null) controls[type] = effectiveBase.resolve(ctl);
    }
    // Only the root device's own fields (not nested sub-devices).
    String? own(String name) {
      for (final c in root.childElements) {
        if (c.name.local == name) return c.innerText.trim();
      }
      return null;
    }

    return UpnpDescription(
      friendlyName: own('friendlyName'),
      manufacturer: own('manufacturer'),
      modelName: own('modelName'),
      modelNumber: own('modelNumber'),
      deviceType: own('deviceType'),
      controlUrls: controls,
    );
  }
}

/// SSDP discovery over UDP multicast. Requires the multicast lock on Android.
class SsdpClient {
  static final _group = InternetAddress('239.255.255.250');

  Future<List<SsdpResponse>> search({
    String st = 'ssdp:all',
    Duration listen = const Duration(seconds: 3),
  }) async {
    final results = <String, SsdpResponse>{};
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      socket.multicastHops = 2;
      final msg = utf8.encode('M-SEARCH * HTTP/1.1\r\n'
          'HOST: 239.255.255.250:1900\r\n'
          'MAN: "ssdp:discover"\r\n'
          'MX: 2\r\n'
          'ST: $st\r\n'
          'USER-AGENT: Android UPnP/1.1 WiFiMonitor/1.0\r\n\r\n');
      final done = Completer<void>();
      final sub = socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket!.receive();
        if (dg == null) return;
        final r = SsdpResponse.parse(utf8.decode(dg.data, allowMalformed: true), dg.address);
        if (r != null) results['${r.from.address}|${r.location}|${r.st}'] = r;
      });
      // Send twice: UDP may drop packets.
      socket.send(msg, _group, 1900);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      socket.send(msg, _group, 1900);
      Timer(listen, () {
        if (!done.isCompleted) done.complete();
      });
      await done.future;
      await sub.cancel();
    } on SocketException {
      // Multicast unavailable (e.g. mobile data); return what we have.
    } finally {
      socket?.close();
    }
    return results.values.toList();
  }
}

class UpnpHttp {
  UpnpHttp({HttpClient? client}) : _client = client ?? (HttpClient()..connectionTimeout = const Duration(seconds: 3));
  final HttpClient _client;

  Future<UpnpDescription?> describe(Uri location) async {
    try {
      final req = await _client.getUrl(location).timeout(const Duration(seconds: 3));
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) {
        await res.drain<void>();
        return null;
      }
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 4));
      if (body.length > 512 * 1024) return null;
      return UpnpDescription.parse(body, location);
    } catch (_) {
      return null;
    }
  }

  /// Calls a SOAP action and returns the response's child values.
  Future<Map<String, String>> soap(Uri control, String serviceType, String action,
      {Map<String, String> args = const {}}) async {
    final argXml = args.entries.map((e) => '<${e.key}>${e.value}</${e.key}>').join();
    final body = '<?xml version="1.0"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        '<s:Body><u:$action xmlns:u="$serviceType">$argXml</u:$action></s:Body></s:Envelope>';
    final req = await _client.postUrl(control).timeout(const Duration(seconds: 4));
    req.headers.set('Content-Type', 'text/xml; charset="utf-8"');
    req.headers.set('SOAPAction', '"$serviceType#$action"');
    final bytes = utf8.encode(body);
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close().timeout(const Duration(seconds: 5));
    final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) {
      throw HttpException('UPnP $action failed (HTTP ${res.statusCode})');
    }
    return parseSoapResponse(text, action);
  }

  static Map<String, String> parseSoapResponse(String text, String action) {
    final doc = XmlDocument.parse(text);
    final out = <String, String>{};
    for (final el in doc.findAllElements('${action}Response', namespaceUri: '*')) {
      for (final c in el.childElements) {
        out[c.name.local] = c.innerText.trim();
      }
    }
    return out;
  }

  void close() => _client.close(force: true);
}
