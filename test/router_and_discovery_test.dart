import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wifi_monitor/services/network_scanner.dart';
import 'package:wifi_monitor/services/router_clients.dart';
import 'package:wifi_monitor/services/upnp.dart';

/// Minimal fake of OpenWrt's rpcd /ubus JSON-RPC endpoint, following the
/// documented request/response shapes.
class FakeOpenWrt {
  late HttpServer server;
  final String password;
  final bool withNlbw;
  final bool allowExec;
  int nlbwRx = 2500000000;
  FakeOpenWrt({this.password = 'secret', this.withNlbw = true, this.allowExec = true});

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      if (req.uri.path != '/ubus') {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
      final p = body['params'] as List;
      final session = p[0] as String, obj = p[1] as String, method = p[2] as String;
      final args = p[3] as Map;
      Object result;
      if (obj == 'session' && method == 'login') {
        result = args['password'] == password ? [0, {'ubus_rpc_session': 'abc123'}] : [6];
      } else if (session != 'abc123') {
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'error': {'code': -32002, 'message': 'Access denied'}}));
        await req.response.close();
        return;
      } else {
        result = switch ('$obj.$method') {
          'system.board' => [0, {'hostname': 'OpenWrt-Home', 'model': 'GL.iNet GL-MT3000', 'release': {'description': 'OpenWrt 24.10.4'}}],
          'luci-rpc.getHostHints' => [0, {
              'AA:BB:CC:00:00:01': {'ipaddrs': ['192.168.1.50'], 'name': 'smart-tv'},
              'AA:BB:CC:00:00:02': {'ipaddrs': ['192.168.1.51'], 'name': 'laptop'},
            }],
          'luci-rpc.getDHCPLeases' => [0, {'dhcp_leases': [
              {'hostname': 'smart-tv', 'ipaddr': '192.168.1.50', 'macaddr': 'aa:bb:cc:00:00:01', 'expires': 3000},
            ]}],
          'file.exec' => !allowExec
              ? [6]
              : switch ((args['command'] as String)) {
                  '/sbin/ip' => [0, {'code': 0, 'stdout':
                      '192.168.1.50 dev br-lan lladdr aa:bb:cc:00:00:01 REACHABLE\n'
                      '192.168.1.51 dev br-lan lladdr aa:bb:cc:00:00:02 FAILED\n'}],
                  '/usr/sbin/nlbw' => withNlbw
                      ? [0, {'code': 0, 'stdout': jsonEncode({
                          'columns': ['mac', 'conns', 'rx_bytes', 'rx_pkts', 'tx_bytes', 'tx_pkts'],
                          'data': [
                            ['aa:bb:cc:00:00:01', 10, nlbwRx, 1, 120000000, 1],
                            ['aa:bb:cc:00:00:02', 3, 1000, 1, 500, 1],
                          ]})}]
                      : [0, {'code': 127, 'stdout': ''}],
                  _ => [6],
                },
          'network.interface.wan.status' => [0, {'l3_device': 'eth0'}],
          'network.device.status' => [0, {'statistics': {'rx_bytes': 9000000000, 'tx_bytes': 700000000}}],
          _ => [2],
        };
      }
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'jsonrpc': '2.0', 'id': body['id'], 'result': result}));
      await req.response.close();
    });
  }

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');
  Future<void> stop() => server.close(force: true);
}

void main() {
  group('OpenWrt integration', () {
    test('login failure is reported clearly', () async {
      final f = FakeOpenWrt();
      await f.start();
      final c = OpenWrtClient(baseUrl: f.base, username: 'root', password: 'wrong');
      await expectLater(c.login(), throwsA(isA<RouterException>().having((e) => e.message, 'message', contains('wrong'))));
      c.close();
      await f.stop();
    });

    test('reads model, devices, online state, per-device and total traffic', () async {
      final f = FakeOpenWrt();
      await f.start();
      final c = OpenWrtClient(baseUrl: f.base, username: 'root', password: 'secret');
      await c.login();
      final r = await c.read();
      expect(r.name, 'OpenWrt-Home');
      expect(r.model, 'GL.iNet GL-MT3000');
      expect(r.capabilities.connectedDevices, isTrue);
      expect(r.capabilities.perDeviceTraffic, isTrue);
      expect(r.capabilities.totalTraffic, isTrue);
      final tv = r.devices.firstWhere((d) => d.mac == 'aa:bb:cc:00:00:01');
      expect(tv.hostname, 'smart-tv');
      expect(tv.online, isTrue);
      expect(r.devices.firstWhere((d) => d.mac == 'aa:bb:cc:00:00:02').online, isFalse);
      expect(r.perDevice['aa:bb:cc:00:00:01'], (2500000000, 120000000));
      expect(r.total, (9000000000, 700000000));
      c.close();
      await f.stop();
    });

    test('router without nlbwmon: no per-device usage, limitation explained', () async {
      final f = FakeOpenWrt(withNlbw: false);
      await f.start();
      final c = OpenWrtClient(baseUrl: f.base, username: 'root', password: 'secret');
      final r = await c.read();
      expect(r.capabilities.perDeviceTraffic, isFalse);
      expect(r.capabilities.connectedDevices, isTrue);
      expect(r.notes.join(' '), contains('nlbwmon'));
      c.close();
      await f.stop();
    });

    test('unsupported router (no ubus endpoint) is detected', () async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((r) async {
        r.response.statusCode = 404;
        await r.response.close();
      });
      final c = OpenWrtClient(baseUrl: Uri.parse('http://127.0.0.1:${s.port}'), username: 'admin', password: 'x');
      await expectLater(c.login(), throwsA(isA<RouterException>().having((e) => e.message, 'm', contains('does not expose'))));
      c.close();
      await s.close(force: true);
    });

    test('unreachable router', () async {
      final tmp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = tmp.port;
      await tmp.close();
      final c = OpenWrtClient(baseUrl: Uri.parse('http://127.0.0.1:$port'), username: 'root', password: 'x');
      await expectLater(c.login(), throwsA(isA<RouterException>().having((e) => e.message, 'm', contains('not reachable'))));
      c.close();
    });

    test('parsers', () {
      expect(OpenWrtClient.parseIpNeigh('10.0.0.2 dev br-lan lladdr AA:00:00:00:00:01 STALE'), {'aa:00:00:00:00:01': 'STALE'});
      expect(
        OpenWrtClient.parseNlbwJson('{"columns":["mac","rx_bytes","tx_bytes"],"data":[["AA:01",5,6],["aa:01",1,1]]}'),
        {'aa:01': (6, 7)},
      );
      expect(() => OpenWrtClient.parseNlbwJson('{"columns":["ip"],"data":[]}'), throwsFormatException);
      expect(OpenWrtClient.parseUbusResult({'result': [0, {'a': 1}]}), {'a': 1});
      expect(() => OpenWrtClient.parseUbusResult({'result': [6]}), throwsA(isA<RouterException>()));
    });
  });

  group('UPnP', () {
    const desc = '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <device>
    <deviceType>urn:schemas-upnp-org:device:InternetGatewayDevice:1</deviceType>
    <friendlyName>Home Router</friendlyName>
    <manufacturer>ACME</manufacturer>
    <modelName>AX3000</modelName>
    <modelNumber>v2</modelNumber>
    <deviceList><device>
      <deviceType>urn:schemas-upnp-org:device:WANDevice:1</deviceType>
      <friendlyName>WANDevice</friendlyName>
      <serviceList><service>
        <serviceType>urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1</serviceType>
        <controlURL>/ctl/CmnIfCfg</controlURL>
      </service></serviceList>
    </device></deviceList>
  </device>
</root>''';

    test('parses device description and control URL', () {
      final d = UpnpDescription.parse(desc, Uri.parse('http://192.168.1.1:5000/rootDesc.xml'));
      expect(d.friendlyName, 'Home Router');
      expect(d.modelName, 'AX3000');
      expect(d.isInternetGateway, isTrue);
      expect(d.wanCommonInterfaceConfig.toString(), 'http://192.168.1.1:5000/ctl/CmnIfCfg');
    });

    test('parses SOAP response', () {
      const soap = '''<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>
<u:GetTotalBytesReceivedResponse xmlns:u="urn:schemas-upnp-org:service:WANCommonInterfaceConfig:1">
<NewTotalBytesReceived>123456</NewTotalBytesReceived>
</u:GetTotalBytesReceivedResponse></s:Body></s:Envelope>''';
      expect(UpnpHttp.parseSoapResponse(soap, 'GetTotalBytesReceived'), {'NewTotalBytesReceived': '123456'});
    });

    test('UPnP IGD client reads totals from a local SOAP server', () async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((req) async {
        final action = req.headers.value('SOAPAction') ?? '';
        await req.drain<void>();
        if (action.contains('GetAddonInfos')) {
          req.response.statusCode = 500;
        } else {
          final name = action.contains('Received') ? 'NewTotalBytesReceived' : 'NewTotalBytesSent';
          final act = action.contains('Received') ? 'GetTotalBytesReceived' : 'GetTotalBytesSent';
          req.response.write('<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
              '<u:${act}Response xmlns:u="x"><$name>${action.contains('Received') ? 5000 : 700}</$name></u:${act}Response>'
              '</s:Body></s:Envelope>');
        }
        await req.response.close();
      });
      final base = Uri.parse('http://127.0.0.1:${s.port}/rootDesc.xml');
      final c = UpnpIgdClient(location: base, description: UpnpDescription.parse(desc, base));
      final r = await c.read();
      expect(r.total, (5000, 700));
      expect(r.totalIs32Bit, isTrue);
      expect(r.capabilities.perDeviceTraffic, isFalse);
      expect(r.capabilities.connectedDevices, isFalse);
      expect(r.name, 'Home Router');
      c.close();
      await s.close(force: true);
    });

    test('SSDP response parsing', () {
      final r = SsdpResponse.parse(
        'HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=120\r\nLOCATION: http://192.168.1.1:5000/rootDesc.xml\r\n'
        'SERVER: Linux UPnP/1.1 MiniUPnPd/2.3\r\nST: upnp:rootdevice\r\nUSN: uuid:1::upnp:rootdevice\r\n\r\n',
        InternetAddress('192.168.1.1'),
      );
      expect(r!.location, 'http://192.168.1.1:5000/rootDesc.xml');
      expect(r.st, 'upnp:rootdevice');
      expect(SsdpResponse.parse('garbage', InternetAddress('1.2.3.4')), isNull);
    });
  });

  group('Scanner helpers', () {
    test('scan range for /24, truncation of large networks, small subnets', () {
      final a = Ipv4.scanRange('192.168.1.20', 24);
      expect(a.hosts.length, 254);
      expect(a.hosts.first, '192.168.1.1');
      expect(a.hosts.last, '192.168.1.254');
      expect(a.truncated, isFalse);
      final b = Ipv4.scanRange('10.1.2.3', 16);
      expect(b.truncated, isTrue);
      expect(b.cidr, '10.1.2.0/24');
      final c = Ipv4.scanRange('192.168.1.20', 28);
      expect(c.hosts.length, 14);
    });

    test('private LAN detection', () {
      expect(Ipv4.isLanPrivate('192.168.0.5'), isTrue);
      expect(Ipv4.isLanPrivate('10.20.0.1'), isTrue);
      expect(Ipv4.isLanPrivate('172.20.1.1'), isTrue);
      expect(Ipv4.isLanPrivate('172.40.1.1'), isFalse);
      expect(Ipv4.isLanPrivate('100.64.1.1'), isFalse);
      expect(Ipv4.isLanPrivate('8.8.8.8'), isFalse);
    });

    test('hostname cleanup', () {
      expect(NetworkScanner.cleanHostname('Living-Room-TV.lan'), 'Living-Room-TV');
      expect(NetworkScanner.cleanHostname('192.168.1.4'), isNull);
      expect(NetworkScanner.cleanHostname(''), isNull);
    });

    test('probe detects open and refusing hosts, not silent ones', () async {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 80, shared: true).catchError(
          (_) => ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
      s.listen((c) => c.destroy());
      // 127.0.0.1 always answers: either the open port or a refusal (RST).
      final r = await NetworkScanner.probeHost('127.0.0.1');
      expect(r, isNotNull);
      await s.close();
    });
  });
}
