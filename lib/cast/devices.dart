import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:multicast_dns/multicast_dns.dart';
import 'package:xml/xml.dart';

/// Como falar com a TV.
enum CastKind {
  /// Roku: ECP (porta 8060), toca o link no player do próprio Roku.
  roku,

  /// Google TV / Chromecast: Google Cast (porta 8009).
  chromecast,

  /// Samsung, LG e outras: DLNA / UPnP AVTransport.
  dlna,
}

class CastDevice {
  const CastDevice({
    required this.id,
    required this.name,
    required this.kind,
    required this.host,
    required this.port,
    this.manufacturer,
    this.model,
    this.avTransportUrl,
    this.renderingControlUrl,
    this.connectionManagerUrl,
  });

  final String id;
  final String name;
  final CastKind kind;
  final String host;
  final int port;
  final String? manufacturer;
  final String? model;

  /// DLNA: endereço SOAP do AVTransport (tocar, pausar, avançar).
  final String? avTransportUrl;

  /// DLNA: endereço SOAP do RenderingControl (volume).
  final String? renderingControlUrl;

  /// DLNA: endereço SOAP do ConnectionManager (lista de formatos que a TV toca).
  final String? connectionManagerUrl;

  String get brand {
    final m = '${manufacturer ?? ''} $name'.toLowerCase();
    if (kind == CastKind.roku || m.contains('roku')) return 'Roku';
    if (kind == CastKind.chromecast) return 'Google TV';
    if (m.contains('samsung')) return 'Samsung';
    if (m.contains('lg')) return 'LG';
    return 'TV';
  }

  @override
  bool operator ==(Object other) => other is CastDevice && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

// ------------------------------------------------------------------- leitura

/// Cabeçalhos de uma resposta SSDP ("HTTP/1.1 200 OK\r\nLOCATION: ...").
Map<String, String> parseSsdp(String message) {
  final headers = <String, String>{};
  for (final line in message.split(RegExp(r'\r?\n')).skip(1)) {
    final i = line.indexOf(':');
    if (i <= 0) continue;
    headers[line.substring(0, i).trim().toUpperCase()] = line.substring(i + 1).trim();
  }
  return headers;
}

String? _text(XmlElement? e, String name) {
  if (e == null) return null;
  final found = e.findAllElements(name).where((x) => x.parent == e).firstOrNull ?? e.findAllElements(name).firstOrNull;
  final t = found?.innerText.trim();
  return t == null || t.isEmpty ? null : t;
}

/// Lê a descrição UPnP (o XML em LOCATION) de uma TV DLNA ou de um Roku.
CastDevice? parseDescription(String xml, String location, {required bool roku}) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(xml);
  } catch (_) {
    return null;
  }
  final device = doc.findAllElements('device').firstOrNull;
  if (device == null) return null;
  final loc = Uri.parse(location);
  final urlBase = Uri.tryParse(_text(doc.rootElement, 'URLBase') ?? '');
  final base = urlBase != null && urlBase.hasScheme && urlBase.host.isNotEmpty ? urlBase : loc;
  final udn = _text(device, 'UDN') ?? location;
  final name = _text(device, 'friendlyName') ?? 'TV';
  final manufacturer = _text(device, 'manufacturer');
  final model = _text(device, 'modelName');

  if (roku) {
    return CastDevice(
      id: 'roku:$udn',
      name: name,
      kind: CastKind.roku,
      host: loc.host,
      port: loc.hasPort ? loc.port : 8060,
      manufacturer: manufacturer ?? 'Roku',
      model: model,
    );
  }

  String? controlFor(String service) {
    for (final s in doc.findAllElements('service')) {
      final type = _text(s, 'serviceType') ?? '';
      if (type.contains(service)) {
        final url = _text(s, 'controlURL');
        if (url != null) return base.resolve(url).toString();
      }
    }
    return null;
  }

  final av = controlFor('AVTransport');
  if (av == null) return null; // não toca vídeo por DLNA
  return CastDevice(
    id: 'dlna:$udn',
    name: name,
    kind: CastKind.dlna,
    host: loc.host,
    port: loc.hasPort ? loc.port : 80,
    manufacturer: manufacturer,
    model: model,
    avTransportUrl: av,
    renderingControlUrl: controlFor('RenderingControl'),
    connectionManagerUrl: controlFor('ConnectionManager'),
  );
}

/// Texto TXT do mDNS do Chromecast: "id=...", "fn=Sala", "md=Chromecast".
Map<String, String> parseTxt(String text) {
  final out = <String, String>{};
  for (final part in text.split(RegExp(r'[\n\x00]'))) {
    final i = part.indexOf('=');
    if (i > 0) out[part.substring(0, i)] = part.substring(i + 1);
  }
  return out;
}

// ------------------------------------------------------------------- descoberta

/// Procura TVs na rede local: SSDP (Roku, Samsung, LG) e mDNS (Google TV).
class CastDiscovery extends ChangeNotifier {
  CastDiscovery({http.Client? client}) : _client = client ?? http.Client();
  static final instance = CastDiscovery();

  static const _multicast = MethodChannel('sabuflix/multicast');
  final http.Client _client;
  final _devices = <String, CastDevice>{};
  bool scanning = false;

  /// TVs encontradas, uma por aparelho (a mesma TV pode responder por dois protocolos:
  /// fica o melhor — Google Cast, depois Roku, depois DLNA).
  List<CastDevice> get devices {
    final byHost = <String, CastDevice>{};
    for (final d in _devices.values) {
      final current = byHost[d.host];
      if (current == null || d.kind.index < current.kind.index || _rank(d) < _rank(current)) byHost[d.host] = d;
    }
    return byHost.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  static int _rank(CastDevice d) => switch (d.kind) {
    CastKind.chromecast => 0,
    CastKind.roku => 1,
    CastKind.dlna => 2,
  };

  void _add(CastDevice d) {
    _devices[d.id] = d;
    notifyListeners();
  }

  /// Procura por [duration]. Pode ser chamado de novo: o que já foi achado fica.
  Future<void> scan({Duration duration = const Duration(seconds: 6)}) async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    try {
      await _multicast.invokeMethod<void>('acquire');
    } catch (_) {}
    try {
      await Future.wait([_ssdp(duration), _mdns(duration)]);
    } finally {
      try {
        await _multicast.invokeMethod<void>('release');
      } catch (_) {}
      scanning = false;
      notifyListeners();
    }
  }

  Future<void> _ssdp(Duration duration) async {
    RawDatagramSocket? socket;
    final seen = <String>{};
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.multicastHops = 4;
      final targets = ['roku:ecp', 'urn:schemas-upnp-org:device:MediaRenderer:1'];
      void search() {
        for (final st in targets) {
          final msg =
              'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: $st\r\n\r\n';
          socket?.send(utf8.encode(msg), InternetAddress('239.255.255.250'), 1900);
        }
      }

      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket?.receive();
        if (dg == null) return;
        final headers = parseSsdp(utf8.decode(dg.data, allowMalformed: true));
        final location = headers['LOCATION'];
        final st = headers['ST'] ?? '';
        if (location == null || !seen.add('$st|$location')) return;
        unawaited(_describe(location, roku: st.contains('roku')));
      });
      // Repete a busca: UDP perde pacotes, e TVs em repouso demoram a responder.
      search();
      await Future<void>.delayed(const Duration(milliseconds: 700));
      search();
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      search();
      await Future<void>.delayed(duration - const Duration(milliseconds: 2200));
    } catch (_) {
      // Sem rede local: segue sem SSDP.
    } finally {
      socket?.close();
    }
  }

  Future<void> _describe(String location, {required bool roku}) async {
    try {
      final res = await _client.get(Uri.parse(location)).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return;
      final device = parseDescription(utf8.decode(res.bodyBytes, allowMalformed: true), location, roku: roku);
      if (device != null) _add(device);
    } catch (_) {}
  }

  Future<void> _mdns(Duration duration) async {
    final client = MDnsClient(
      rawDatagramSocketFactory: (
        dynamic host,
        int port, {
        bool reuseAddress = true,
        bool reusePort = false,
        int ttl = 1,
      }) => RawDatagramSocket.bind(host, port, reuseAddress: true, reusePort: false, ttl: ttl),
    );
    try {
      await client.start();
      const service = '_googlecast._tcp.local';
      await for (final ptr in client.lookup<PtrResourceRecord>(
        ResourceRecordQuery.serverPointer(service),
        timeout: duration,
      )) {
        unawaited(_resolveCast(client, ptr.domainName));
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
    } catch (_) {
      // mDNS indisponível (porta ocupada, sem Wi-Fi): segue sem Google Cast.
    } finally {
      client.stop();
    }
  }

  Future<void> _resolveCast(MDnsClient client, String instance) async {
    try {
      final srv = await client
          .lookup<SrvResourceRecord>(ResourceRecordQuery.service(instance), timeout: const Duration(seconds: 3))
          .first;
      final txt = await client
          .lookup<TxtResourceRecord>(ResourceRecordQuery.text(instance), timeout: const Duration(seconds: 3))
          .map((t) => parseTxt(t.text))
          .firstWhere((_) => true, orElse: () => const {});
      final ip = await client
          .lookup<IPAddressResourceRecord>(
            ResourceRecordQuery.addressIPv4(srv.target),
            timeout: const Duration(seconds: 3),
          )
          .first;
      final id = txt['id'] ?? instance;
      _add(
        CastDevice(
          id: 'cast:$id',
          name: txt['fn'] ?? instance.split('.').first,
          kind: CastKind.chromecast,
          host: ip.address.address,
          port: srv.port,
          manufacturer: 'Google',
          model: txt['md'],
        ),
      );
    } catch (_) {}
  }
}
